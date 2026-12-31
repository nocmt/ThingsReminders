import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct CompletionHistoryTests {
    @Test func localDayGroupsAndMissingDates() async throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = try #require(cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 5)))
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "list", title: "工作")]
        store.reminders = [0, -1, -6, -1446, -2886].map { offset in
            ReminderItem(id: "\(offset)", listID: "list", title: "任务", dueDate: now,
                         isCompleted: true, completionDate: now.addingTimeInterval(Double(offset * 60)))
        }
        store.reminders.append(ReminderItem(id: "unknown", listID: "list", title: "旧记录", isCompleted: true))
        let state = AppState(store: store)
        await state.bootstrap()
        let groups = state.logbookSections(now: now, calendar: cal)
        #expect(groups.map(\.title) == ["今天，周五", "昨天，周四", "2026年12月30日，周三", "2026年12月29日，周二", "完成日期未知"])
        #expect(groups.first?.items.map(\.id) == ["0", "-1"])
        #expect(groups.first?.date == cal.startOfDay(for: now))
    }

    @Test func collapsedRowsCannotBeSelectedAndSearchRevealsThem() async throws {
        let now = Date()
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "list", title: "工作")]
        store.reminders = [
            ReminderItem(id: "a", listID: "list", title: "本周汇报", isCompleted: true, completionDate: now),
            ReminderItem(id: "b", listID: "list", title: "昨日汇报", isCompleted: true, completionDate: now.addingTimeInterval(-172800))
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.logbook)
        let section = try #require(state.logbookPage().sections.first)
        state.selectSingle(id: "a")
        state.toggleCompletionDay(section)
        #expect(state.activeSelectedIDs.isEmpty)
        state.selectAllVisible()
        #expect(state.activeSelectedIDs == ["b"])
        #expect(state.logbookPage().totalCount == 2)
        let match = try #require(state.quickFindResults(query: "本周汇报").first)
        state.activateQuickFindMatch(match)
        #expect(state.visibleOrderedItemIDs() == ["a", "b"])
        #expect(state.selectedReminderID == "a")
        #expect(store.updateCallCount == 0)
    }

    @Test func legacyDestinationsAndTagCase() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "list", title: "工作")]
        store.reminders = [
            ReminderItem(id: "1", listID: "list", title: "复盘", tags: ["Review"]),
            ReminderItem(id: "2", listID: "list", title: "交付", tags: ["review"])
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        #expect(state.allKnownTags.count == 1)
        #expect(Array(state.allSidebarDestinations().suffix(3)) == [.smart(.logbook), .smart(.abandoned), .smart(.trash)])
        state.selectedDestination = .smart(.logbook)
        state.navigateSidebar(delta: 1)
        #expect(state.selectedDestination == .smart(.abandoned))
        state.navigateSidebar(delta: 1)
        #expect(state.selectedDestination == .smart(.trash))
        state.browseTag("Review")
        #expect(Set(state.visibleOrderedItemIDs()) == ["1", "2"])
        for (title, id) in [("日志簿", "logbook"), ("已完成", "logbook"), ("已放弃", "abandoned"),
                            ("放弃", "abandoned"), ("回收站", "trash"), ("垃圾桶", "trash")] {
            #expect(state.quickFindResults(query: title).contains { $0.id == "dest:smart:" + id })
        }
    }

    @Test func completedAndAbandonedHaveSeparateListsAndCounts() async throws {
        let now = Date()
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "list", title: "工作")]
        var abandoned = ReminderItem(id: "abandoned", listID: "list", title: "放弃的方案",
                                     isCompleted: true, completionDate: now)
        abandoned.setCanceled(true)
        store.reminders = [
            ReminderItem(id: "completed", listID: "list", title: "完成的方案",
                         isCompleted: true, completionDate: now),
            abandoned,
            ReminderItem(id: "open", listID: "list", title: "进行中")
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        #expect(state.totalCompletedCount == 1)
        #expect(state.abandonedReminders().map(\.id) == ["abandoned"])
        #expect(state.sidebarBadgeCount(for: .abandoned) == 1)
        #expect(state.logbookPage().sections.flatMap(\.items).map(\.id) == ["completed"])
        state.selectedDestination = .smart(.abandoned)
        #expect(state.visibleOrderedItemIDs() == ["abandoned"])
        state.selectSingle(id: "abandoned")
        await state.cancelSelected()
        #expect(state.abandonedReminders().isEmpty)
        #expect(state.reminder(for: "abandoned")?.isCompleted == false)
        #expect(state.reminder(for: "abandoned")?.isCanceled == false)
    }
}
