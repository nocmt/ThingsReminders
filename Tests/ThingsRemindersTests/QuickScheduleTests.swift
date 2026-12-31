import Foundation
import Testing
@testable import ThingsRemindersCore

struct QuickScheduleTests {
    @Test func dayPreservesTimeAndOtherMetadata() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 16, minute: 45))!
        let item = ReminderItem(id: "t", listID: "a", title: "排期", tags: ["工作"], dueDate: date,
                                hasDueTime: true, deadlineDate: date, priority: .high, recurrenceRule: .daily)
        let next = cal.date(byAdding: .day, value: 1, to: date)!
        let changed = try #require(QuickSchedule.day(next).applying(to: item, calendar: cal))
        #expect(changed.dueDate == next)
        #expect(changed.deadlineDate == date)
        #expect(changed.tags == ["工作"])
        #expect(changed.recurrenceRule == .daily)
        #expect(QuickSchedule.clear.applying(to: item) == nil)
        #expect(QuickSchedule.time(hour: 25, minute: 0).applying(to: item) == nil)
        #expect(QuickSchedule.allDay.applying(to: item, calendar: cal)?.dueDate == cal.startOfDay(for: date))
    }

    @MainActor @Test func bulkScheduleHonorsWritableListsAndUndo() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "a", title: "工作"), ReminderList(id: "b", title: "共享", allowsContentModifications: false)]
        store.reminders = [ReminderItem(id: "1", listID: "a", title: "第一项", tags: ["某天"]),
                           ReminderItem(id: "2", listID: "b", title: "只读")]
        let state = AppState(store: store)
        await state.bootstrap()
        await state.applyQuickSchedule(.time(hour: 15, minute: 30), ids: ["1","2","1"])
        #expect(store.updateCallCount == 1)
        #expect(state.reminder(for: "1")?.hasDueTime == true)
        #expect(state.reminder(for: "2")?.dueDate == nil)
        #expect(state.errorMessage != nil)
        await state.undo()
        #expect(state.reminder(for: "1")?.isSomeday == true)
    }
}
