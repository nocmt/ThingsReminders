import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct ListWorkspaceTests {
    private func makeState() async -> (AppState, MockRemindersStore) {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "in", title: "默认", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()
        return (state, store)
    }

    @Test func topListAndGroupStayTogetherAfterRefresh() async throws {
        let (state, store) = await makeState()
        #expect(await state.addWorkspaceList(name: " 工作 ", parent: nil, colorHex: "#FF0011"))
        #expect(state.selectedDestination == .area("工作"))
        state.toggleAreaCollapsed("工作")
        #expect(await state.addWorkspaceList(name: "客户", parent: "工作", colorHex: "#5588AA"))
        let id = try #require(state.areaGroups.first?.projectLists.first?.id)
        #expect(!state.collapsedAreaIDs.contains("工作"))
        #expect(state.selectedDestination == .project(id))
        #expect(await state.addInlineTask("整理合同"))
        let childTask = try #require(state.selectedReminderID)
        #expect(state.reminder(for: childTask)?.listID == id)
        state.selectedDestination = .area("工作")
        #expect(await state.addInlineTask("安排会议"))
        let directTask = try #require(state.selectedReminderID)
        let fresh = AppState(store: store)
        await fresh.bootstrap()
        fresh.selectedDestination = .area("工作")
        #expect(fresh.visibleOrderedItemIDs() == [childTask, directTask])
        #expect(fresh.areaOpenCount(for: "工作") == 2)
        #expect(fresh.areaDirectTasks(for: "工作").map(\.id) == [directTask])
        #expect(fresh.visibleGroups(in: "工作").first?.title == "工作/客户")
        #expect(fresh.visibleGroups(in: "工作").first?.colorHex == "#5588AA")
        fresh.selectedDestination = .project(id)
        #expect(fresh.visibleOrderedItemIDs() == [childTask])
    }

    @Test func dateAndTagViewsNeverOwnOrMoveTasks() async throws {
        let (state, store) = await makeState()
        #expect(await state.addWorkspaceList(name: "学习", parent: nil, colorHex: "#334455"))
        #expect(await state.addWorkspaceList(name: "阅读", parent: "学习", colorHex: "#334455"))
        let id = try #require(state.visibleGroups(in: "学习").first?.id)
        state.selectedDestination = .smart(.today)
        state.selectedTagFilter = "复盘"
        #expect(await state.addInlineTask("看论文", location: .group(id)))
        let first = try #require(store.reminders.first)
        #expect(first.listID == id)
        #expect(first.displayTags == ["复盘"])
        #expect(state.visibleOrderedItemIDs() == [first.id])
        state.selectedDestination = .smart(.upcoming)
        state.selectedTagFilter = "复盘"
        #expect(await state.addInlineTask("做笔记", location: .list("学习")))
        let second = try #require(store.reminders.last)
        #expect(second.listID == state.areaGroup(named: "学习")?.directList?.id)
        #expect(state.visibleOrderedItemIDs() == [second.id])
        state.browseTag("复盘")
        #expect(Set(state.visibleOrderedItemIDs()) == [first.id, second.id])
        #expect(await state.addInlineTask("讨论", location: .group(id)))
        #expect(store.reminders.last?.displayTags == ["复盘"])
        #expect(state.visibleOrderedItemIDs().count == 3)
        #expect(store.updateCallCount == 0)
        #expect(store.reminders.count == 3)
    }

    @Test func invalidNamesAndUnavailableDestinationsDoNotFallBackToAnotherList() async {
        let (state, store) = await makeState()
        for title in ["", "  ", "收件箱", "回收站", "工作/项目", "工作／项目", "默认"] {
            #expect(await state.addWorkspaceList(name: title, parent: nil, colorHex: "#FF0011") == false)
        }
        #expect(await state.addWorkspaceList(name: "复习", parent: "不存在", colorHex: "#FF0011") == false)
        #expect(store.lists.count == 1)
        #expect(await state.addWorkspaceList(name: "Study", parent: nil, colorHex: "#FF0011"))
        #expect(await state.addWorkspaceList(name: "study", parent: nil, colorHex: "#FF0011") == false)
        #expect(await state.addWorkspaceList(name: "语言", parent: "Study", colorHex: "#FF0011"))
        #expect(await state.addWorkspaceList(name: "语言", parent: "Study", colorHex: "#FF0011") == false)
        state.selectedDestination = .smart(.today)
        #expect(await state.addInlineTask("不可写", location: .group("missing")) == false)
        #expect(await state.createTaskFromQuickEntry(ReminderDraft(title: "不可写"), targetAreaName: "missing") == false)
        #expect(store.reminders.isEmpty)
        #expect(store.lists.count == 3)
    }

    @Test func inspectorEditsPreserveGroupAndSurviveRefresh() async throws {
        let (state, store) = await makeState()
        #expect(await state.addWorkspaceList(name: "工作", parent: nil, colorHex: "#DD3333"))
        #expect(await state.addWorkspaceList(name: "本周", parent: "工作", colorHex: "#4455FF"))
        let group = try #require(state.visibleGroups(in: "工作").first)
        #expect(await state.addInlineTask("评审"))
        let task = try #require(state.selectedReminderID)
        await state.toggleTagOnSelected(ReminderItem.pinTag)
        #expect(await state.editTaskText(id: task, checklist: [ChecklistItem(title: "对照设计稿")]))
        await state.refresh()
        let saved = try #require(state.reminder(for: task))
        #expect(saved.isPinned)
        #expect(saved.checklist.first?.title == "对照设计稿")
        #expect(saved.listID == group.id)
        #expect(state.visibleOrderedItemIDs() == [task])
        #expect(state.areaDirectTasks(for: "工作").isEmpty)
        #expect(store.reminders.count == 1)
    }

    @Test func explicitDestinationRequiredWhenDefaultIsAGroup() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "group", title: "学习/阅读", isDefault: true),
            ReminderList(id: "shared", title: "工作/共享", allowsContentModifications: false)
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.today)
        #expect(await state.addInlineTask("无默认清单") == false)
        #expect(await state.addInlineTask("只读", location: .group("shared")) == false)
        #expect(await state.createTaskFromQuickEntry(ReminderDraft(title: "只读", listID: "shared")) == false)
        #expect(store.reminders.isEmpty)
        #expect(await state.addInlineTask("明确指定", location: .group("group")))
        #expect(store.reminders.first?.listID == "group")
    }
}
