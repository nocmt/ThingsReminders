import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct WorkspaceTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 8))!
    }

    private func makeStore() -> MockRemindersStore {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "in", title: "收件箱", isDefault: true),
            ReminderList(id: "w", title: "工作/每周跟进"),
            ReminderList(id: "r", title: "只读", allowsContentModifications: false)
        ]
        return store
    }

    @Test func detailMarkdownUsesOnlyPublicContent() {
        let item = ReminderItem(id: "1", listID: "w", title: "评审", notesBody: "参会人",
                                checklist: [ChecklistItem(title: "预览", isCompleted: true)],
                                tags: [ReminderItem.pinTag, "周会"], url: URL(string: "https://example.com"))
        let markdown = item.detailMarkdown(list: makeStore().lists[1],
                                           children: [ReminderItem(id: "c", listID: "w", title: "发送")])
        #expect(markdown.contains("工作 / 每周跟进"))
        #expect(markdown.contains("#周会"))
        #expect(!markdown.contains(ReminderItem.pinTag))
        #expect(markdown.contains("- [x] 预览"))
        #expect(markdown.contains("- [ ] 发送"))
        #expect(markdown.contains("参会人"))
        #expect(markdown.contains("https://example.com"))
    }

    @Test func unfiledTasksRemainReachableWithoutInboxNavigation() async throws {
        let store = makeStore()
        let item = ReminderItem(id: "a", listID: "in", title: "没有排期")
        store.reminders = [item]
        let state = AppState(store: store)
        await state.bootstrap()
        #expect(!state.allSidebarDestinations().contains(.smart(.inbox)))
        #expect(state.quickFindResults(query: "收件箱").isEmpty)
        let match = try #require(state.quickFindResults(query: "没有排期").first)
        state.activateQuickFindMatch(match)
        #expect(state.selectedDestination == .smart(.anytime))
        #expect(state.visibleOrderedItemIDs() == ["a"])
        #expect(state.sidebarBadgeCount(for: .anytime) == 1)
        #expect(store.reminders == [item])
        #expect(store.updateCallCount == 0 && store.deleteCallCount == 0)
    }

    @Test func movingToUnfiledKeepsScheduleAndCanBeUndone() async throws {
        let store = makeStore()
        let item = ReminderItem(id: "a", listID: "w", title: "评审", tags: ["工作"], dueDate: now, hasDueTime: true)
        store.reminders = [item]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .project("w")
        state.selectSingle(id: item.id)
        await state.moveSelectedToUnfiled()
        let moved = try #require(store.reminders.first)
        #expect(moved.listID == "in")
        #expect(moved.dueDate == now && moved.hasDueTime)
        #expect(moved.tags == item.tags)
        await state.undo()
        #expect(store.reminders.first?.listID == "w")
        #expect(store.reminders.first?.dueDate == now)
    }

    @Test func inlineEntryPreservesContextAndCanBeUndone() async throws {
        let store = makeStore()
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .project("w")
        state.selectedTagFilter = "跟进"
        await state.requestTaskEntry()
        #expect(state.inlineEntryRequest != nil)
        #expect(await state.addInlineTask("  \n") == false)
        #expect(store.reminders.isEmpty)
        #expect(await state.addInlineTask("明天下午三点半 评审", now: now, calendar: calendar))
        let item = try #require(store.reminders.first)
        #expect(item.title == "评审")
        #expect(item.listID == "w")
        #expect(item.displayTags == ["跟进"])
        #expect(item.hasDueTime)
        #expect(item.dueDate == calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 15, minute: 30)))
        await state.undo()
        #expect(store.reminders.isEmpty)
    }

    @Test func inlineEntryHandlesFailureReadOnlyAndOptOut() async throws {
        let store = makeStore()
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .project("r")
        #expect(await state.addInlineTask("明天约谈") == false)
        #expect(state.errorMessage != nil)
        state.selectedDestination = .smart(.week)
        store.failCreateError = RemindersStoreError.permissionDenied
        #expect(await state.addInlineTask("明天约谈") == false)
        #expect(store.reminders.isEmpty)
        store.failCreateError = nil
        #expect(await state.addInlineTask("明天约谈", recognize: false, now: now, calendar: calendar))
        let item = try #require(store.reminders.first)
        #expect(item.title == "明天约谈")
        #expect(item.dueDate == calendar.startOfDay(for: now))
        #expect(state.selectedReminderID == item.id)
        #expect(state.errorMessage == nil)
    }

    @Test func inspectorEditsMergeWithSchedulingAndPreserveUnrelatedContent() async throws {
        let store = makeStore()
        store.reminders = [
            ReminderItem(id: "a", listID: "w", title: "周报", tags: ["复盘"], dueDate: now, priority: .high),
            ReminderItem(id: "b", listID: "r", title: "只读")
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        await state.applyQuickSchedule(.time(hour: 17, minute: 30), ids: ["a"])
        let scheduled = try #require(state.reminder(for: "a"))
        let entries = [ChecklistItem(title: "验收", isCompleted: true)]
        #expect(await state.editTaskText(id: "a", title: "  ", notes: "第一段\n\n第二段\n", checklist: entries))
        let item = try #require(state.reminder(for: "a"))
        #expect(item.title == "周报")
        #expect(item.notesBody == "第一段\n\n第二段")
        #expect(item.checklist == entries)
        #expect(item.dueDate == scheduled.dueDate)
        #expect(item.priority == .high && item.tags == ["复盘"])
        #expect(await state.editTaskText(id: "b", title: "覆盖") == false)
        #expect(store.updateCallCount == 2)
        await state.undo()
        #expect(state.reminder(for: "a") == scheduled)
        store.failUpdateError = RemindersStoreError.permissionDenied
        #expect(await state.editTaskText(id: "a", notes: "写入失败") == false)
        #expect(state.reminder(for: "a") == scheduled)
    }

    @Test func weekUsesLocalDatesAndKeepsSelectionInDisplayOrder() async {
        let store = makeStore()
        func day(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: now)! }
        store.reminders = [
            ReminderItem(id: "past", listID: "w", title: "昨天", dueDate: day(-1)),
            ReminderItem(id: "a", listID: "w", title: "计划", dueDate: now),
            ReminderItem(id: "p", listID: "w", title: "置顶", tags: [ReminderItem.pinTag], dueDate: now.addingTimeInterval(60)),
            ReminderItem(id: "b", listID: "w", title: "最后一天", dueDate: day(6)),
            ReminderItem(id: "next", listID: "w", title: "下周", dueDate: calendar.startOfDay(for: day(7))),
            ReminderItem(id: "done", listID: "w", title: "已完成", tags: ["复盘"], dueDate: day(-2), isCompleted: true, completionDate: now),
            ReminderItem(id: "old", listID: "w", title: "旧记录", dueDate: now, isCompleted: true, completionDate: day(-1))
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.week)
        #expect(state.weekSections(now: now, calendar: calendar).count == 2)
        #expect(state.visibleOrderedItemIDs(now: now, calendar: calendar) == ["p", "a", "b", "done"])
        #expect(!state.allKnownTags.contains(ReminderItem.pinTag))
        state.showsRecentHistory = false
        #expect(state.visibleOrderedItemIDs(now: now, calendar: calendar) == ["p", "a", "b"])
        state.showsRecentHistory = true
        state.selectedTagFilter = "复盘"
        #expect(state.visibleOrderedItemIDs(now: now, calendar: calendar) == ["done"])
    }
}
