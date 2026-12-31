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

    @Test func rangeStoresStartAndEndAndNormalizesAllDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let start = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 15, minute: 0))!
        let end = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 16, minute: 30))!
        let deadline = cal.date(from: DateComponents(year: 2027, month: 1, day: 5))!
        let item = ReminderItem(
            id: "t", listID: "a", title: "排期", tags: ["工作", "someday", "今晚", "anytime"],
            dueDate: start, hasDueTime: true, deadlineDate: deadline, priority: .high
        )

        let changed = try #require(QuickSchedule.range(start: start, end: end, isAllDay: false)
            .applying(to: item, calendar: cal))
        #expect(changed.startDate == start)
        #expect(changed.dueDate == end)
        #expect(changed.hasDueTime)
        #expect(changed.scheduleRange(calendar: cal)?.start == start)
        #expect(changed.scheduleRange(calendar: cal)?.end == end)
        #expect(changed.tags == ["工作"])
        #expect(changed.deadlineDate == deadline)
        #expect(changed.priority == .high)

        let allDayEnd = cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 18, minute: 0))!
        let allDay = try #require(QuickSchedule.range(start: start, end: allDayEnd, isAllDay: true)
            .applying(to: item, calendar: cal))
        #expect(allDay.startDate == cal.startOfDay(for: start))
        #expect(allDay.dueDate == cal.startOfDay(for: allDayEnd))
        #expect(!allDay.hasDueTime)
        #expect(allDay.scheduleRange(calendar: cal)?.start == cal.startOfDay(for: start))
        #expect(allDay.scheduleRange(calendar: cal)?.end == cal.startOfDay(for: allDayEnd))
    }

    @Test func rangeRejectsInvalidAndRecurringSchedules() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let start = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 15, minute: 0))!
        let end = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 16, minute: 0))!
        let previousDay = cal.date(byAdding: .day, value: -1, to: end)!
        let item = ReminderItem(id: "t", listID: "a", title: "排期")
        let recurring = ReminderItem(id: "r", listID: "a", title: "重复", dueDate: start, recurrenceRule: .daily)

        #expect(QuickSchedule.range(start: end, end: start, isAllDay: false).applying(to: item, calendar: cal) == nil)
        #expect(QuickSchedule.range(start: start, end: previousDay, isAllDay: true).applying(to: item, calendar: cal) == nil)
        #expect(QuickSchedule.range(start: start, end: end, isAllDay: false).applying(to: recurring, calendar: cal) == nil)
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

    @MainActor @Test func rangeScheduleIsUndoable() async {
        let cal = Calendar.current
        let start = cal.date(byAdding: .hour, value: 15, to: cal.startOfDay(for: Date()))!
        let end = cal.date(byAdding: .hour, value: 17, to: cal.startOfDay(for: Date()))!
        let original = ReminderItem(id: "1", listID: "a", title: "会议", dueDate: cal.startOfDay(for: Date()))
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "a", title: "工作")]
        store.reminders = [original]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.applyQuickSchedule(.range(start: start, end: end, isAllDay: false), ids: ["1"])
        #expect(state.reminder(for: "1")?.startDate == start)
        #expect(state.reminder(for: "1")?.dueDate == end)
        #expect(state.reminder(for: "1")?.hasDueTime == true)

        await state.undo()
        #expect(state.reminder(for: "1") == original)
    }
}
