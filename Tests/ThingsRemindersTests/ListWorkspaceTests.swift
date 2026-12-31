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

    @Test func taskLocationUsesTheDefaultPoolAndKeepsRealGroupNames() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "system", title: "滴答清单", isDefault: true),
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "home", title: "生活/私事待办"),
            ReminderList(id: "named", title: "工作/滴答清单")
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        #expect(state.taskLocation(for: "system") == .unfiled)
        #expect(state.locationTitle(.unfiled) == "未分组")
        #expect(state.taskLocation(for: "work") == .list("工作"))
        #expect(state.taskLocation(for: "home") == .group("home"))
        #expect(state.locationTitle(.group("home"), compact: true) == "私事待办")
        #expect(state.locationTitle(.group("home")) == "生活 / 私事待办")
        #expect(state.locationTitle(state.taskLocation(for: "named"), compact: true) == "滴答清单")
        #expect(store.lists.first?.title == "滴答清单")
    }

    @Test func moveUsesCapturedTasksAndPreservesChildrenAndSchedule() async throws {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "in", title: "默认", isDefault: true),
            ReminderList(id: "work", title: "工作/阅读"),
            ReminderList(id: "home", title: "生活/阅读")
        ]
        let due = Date()
        store.reminders = [
            ReminderItem(id: "parent", listID: "in", title: "读书", tags: ["本周"], dueDate: due, hasDueTime: true),
            ReminderItem(id: "sibling", listID: "in", title: "笔记"),
            ReminderItem(id: "other", listID: "in", title: "整理")
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        let created = await state.createSubtask(title: "第一章", parentID: "parent")
        let child = try #require(created)
        state.selectSingle(id: "other")
        let targets = ["parent", "sibling"]
        await state.moveTasks(targets, to: .group("home"))
        for id in targets + [child.id] {
            #expect(state.reminder(for: id)?.listID == "home")
        }
        #expect(state.reminder(for: "other")?.listID == "in")
        #expect(state.reminder(for: "parent")?.dueDate == due)
        #expect(state.reminder(for: "parent")?.hasDueTime == true)
        #expect(state.reminder(for: "parent")?.tags == ["本周"])
        #expect(state.directSubtasks(of: "parent").map(\.id) == [child.id])
        await state.undo()
        #expect(store.reminders.allSatisfy { $0.listID == "in" })
        await state.moveTasks(["parent"], to: .list("工作"))
        let direct = try #require(state.areaGroup(named: "工作")?.directList)
        #expect(direct.title == "工作")
        #expect(state.reminder(for: "parent")?.listID == direct.id)
        #expect(state.reminder(for: child.id)?.listID == direct.id)
        #expect(state.reminder(for: "other")?.listID == "in")
    }

    @Test func moveRejectsUnavailableDestinationsAndReadOnlySources() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "in", title: "默认", isDefault: true),
            ReminderList(id: "shared", title: "共享/只读", allowsContentModifications: false),
            ReminderList(id: "archive", title: "已归档/工作/过期")
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "in", title: "笔记"),
            ReminderItem(id: "b", listID: "shared", title: "记录")
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        for target in [TaskLocation.group("shared"), .group("archive"), .group("missing"), .list("共享"), .list("不存在")] {
            await state.moveTasks(["a"], to: target)
        }
        await state.moveTasks(["b"], to: .unfiled)
        #expect(store.updateCallCount == 0)
        #expect(store.lists.count == 3)
    }
}

@MainActor @Test func expandingOneAreaCollapsesOtherMainLists() async {
    let store = MockRemindersStore()
    store.lists = [
        ReminderList(id: "w", title: "工作/抽空去办"),
        ReminderList(id: "w2", title: "工作/当前在办"),
        ReminderList(id: "l", title: "生活/购物清单")
    ]
    let state = AppState(store: store)
    await state.bootstrap()
    state.collapsedAreaIDs = []
    state.expandOnlyArea("工作")
    #expect(!state.collapsedAreaIDs.contains { $0.caseInsensitiveCompare("工作") == .orderedSame })
    #expect(state.collapsedAreaIDs.contains { $0.caseInsensitiveCompare("生活") == .orderedSame })
}
