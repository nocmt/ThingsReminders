import AppKit
import EventKit
import Foundation
import Testing
@testable import ThingsRemindersCore

private enum TestStoreError: LocalizedError {
    case boom(String)
    var errorDescription: String? {
        switch self {
        case .boom(let msg): return msg
        }
    }
}

@Suite("EventKit Store Helpers Tests")
struct EventKitStoreHelpersTests {
    @Test func hexStringAndCGColorRoundTrip() {
        let color = EventKitRemindersStore.cgColor(from: "#509CFF")
        #expect(color != nil)
        #expect(EventKitRemindersStore.hexString(from: color) == "#509CFF")

        let noHash = EventKitRemindersStore.cgColor(from: "34a853")
        #expect(EventKitRemindersStore.hexString(from: noHash) == "#34A853")

        #expect(EventKitRemindersStore.cgColor(from: "#FFF") == nil)
        #expect(EventKitRemindersStore.cgColor(from: "not-a-color") == nil)
        #expect(EventKitRemindersStore.hexString(from: nil) == nil)
    }

    @Test func recurrenceConversionMappings() {
        #expect(EventKitRemindersStore.convertRecurrence(from: nil) == .none)
        #expect(EventKitRemindersStore.ekRecurrenceFrequency(from: .none) == nil)

        let pairs: [(RecurrenceFrequency, EKRecurrenceFrequency)] = [
            (.daily, .daily),
            (.weekly, .weekly),
            (.monthly, .monthly),
            (.yearly, .yearly),
        ]
        for (model, ek) in pairs {
            #expect(EventKitRemindersStore.ekRecurrenceFrequency(from: model) == ek)
            let rule = EKRecurrenceRule(recurrenceWith: ek, interval: 1, end: nil)
            #expect(EventKitRemindersStore.convertRecurrence(from: rule) == model)
        }
    }

    @Test func recurrenceRuleEventKitRoundTripAndInvariants() {
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = TimeZone.current
        let today = greg.startOfDay(for: Date())
        let endDay = greg.date(byAdding: .month, value: 2, to: today)!

        // 1. Round-trip rich rules via EKRecurrenceRule
        let rules: [RecurrenceRule] = [
            .daily,
            RecurrenceRule(frequency: .daily, interval: 3, end: .never, calendar: greg),
            .weekdays,
            .weekends,
            RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [.friday, .monday, .wednesday, .monday], end: .onDate(endDay), calendar: greg),
            RecurrenceRule(frequency: .monthly, interval: 3, end: .afterCount(5), calendar: greg),
            RecurrenceRule(frequency: .yearly, interval: 2, end: .never, calendar: greg),
        ]
        for rule in rules {
            let ek = EventKitRemindersStore.ekRecurrenceRule(from: rule)
            #expect(ek != nil)
            let roundTripped = EventKitRemindersStore.convertRecurrenceRule(from: ek)
            #expect(roundTripped == rule)
        }

        // 2. applySchedule enforces Gregorian calendar, startDateComponents, and replaces same-frequency rules
        let store = EKEventStore()
        let ekReminder = EKReminder(eventStore: store)

        let complexWeekly = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [.monday, .wednesday], end: .afterCount(4), calendar: greg)
        EventKitRemindersStore.applySchedule(
            to: ekReminder,
            dueDate: today,
            hasDueTime: false,
            startDate: nil,
            recurrence: complexWeekly.frequency,
            recurrenceRule: complexWeekly
        )
        #expect(ekReminder.dueDateComponents?.calendar?.identifier == .gregorian)
        #expect(ekReminder.dueDateComponents?.timeZone == nil)
        #expect(ekReminder.startDateComponents?.calendar?.identifier == .gregorian)
        #expect(ekReminder.startDateComponents?.year == ekReminder.dueDateComponents?.year)
        #expect(ekReminder.startDateComponents?.month == ekReminder.dueDateComponents?.month)
        #expect(ekReminder.startDateComponents?.day == ekReminder.dueDateComponents?.day)
        #expect(EventKitRemindersStore.convertRecurrenceRule(from: ekReminder.recurrenceRules?.first) == complexWeekly)

        // Regression test: replacing weekly (interval 2, Mon/Wed, 4x) with plain weekly (interval 1, [], never)
        EventKitRemindersStore.applySchedule(
            to: ekReminder,
            dueDate: today,
            hasDueTime: false,
            startDate: nil,
            recurrence: .weekly,
            recurrenceRule: .weekly
        )
        #expect(ekReminder.recurrenceRules?.count == 1)
        #expect(EventKitRemindersStore.convertRecurrenceRule(from: ekReminder.recurrenceRules?.first) == .weekly)

        // Clearing recurrence removes all rules cleanly
        EventKitRemindersStore.applySchedule(
            to: ekReminder,
            dueDate: today,
            hasDueTime: false,
            startDate: nil,
            recurrence: .none,
            recurrenceRule: nil
        )
        #expect((ekReminder.recurrenceRules ?? []).isEmpty)

        // Setting dueDate = nil with non-nil recurrenceRule NEVER leaves a recurrence rule (prevents EKErrorRecurringReminderRequiresDueDate)
        EventKitRemindersStore.applySchedule(
            to: ekReminder,
            dueDate: nil,
            hasDueTime: false,
            startDate: nil,
            recurrence: .daily,
            recurrenceRule: .daily
        )
        #expect(ekReminder.dueDateComponents == nil)
        #expect(ekReminder.startDateComponents == nil)
        #expect((ekReminder.recurrenceRules ?? []).isEmpty)
    }

    @Test func rangeScheduleRoundTripsStartAndEndTimes() {
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = TimeZone.current
        let start = greg.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 15, minute: 30))!
        let end = greg.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 16, minute: 45))!
        let reminder = EKReminder(eventStore: EKEventStore())

        EventKitRemindersStore.applySchedule(
            to: reminder,
            dueDate: end,
            hasDueTime: true,
            startDate: start,
            recurrence: .none,
            recurrenceRule: nil
        )
        #expect(reminder.startDateComponents?.hour == 15)
        #expect(reminder.startDateComponents?.minute == 30)
        #expect(reminder.dueDateComponents?.hour == 16)
        #expect(reminder.dueDateComponents?.minute == 45)

        EventKitRemindersStore.applySchedule(
            to: reminder,
            dueDate: greg.startOfDay(for: end),
            hasDueTime: false,
            startDate: greg.startOfDay(for: start),
            recurrence: .none,
            recurrenceRule: nil
        )
        #expect(reminder.startDateComponents?.hour == nil)
        #expect(reminder.startDateComponents?.minute == nil)
        #expect(reminder.dueDateComponents?.hour == nil)
        #expect(reminder.dueDateComponents?.minute == nil)
    }

    @MainActor @Test func appStateRecurrenceInvariantsBatchScheduleAndClearing() async {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let deadline = cal.date(byAdding: .day, value: 5, to: today)!
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        store.reminders = [
            ReminderItem(id: "t1", listID: "work", title: "周会"),
            ReminderItem(id: "t2", listID: "work", title: "周报"),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        // 1. scheduleItem with dueDate: nil & recurrenceRule: .daily auto-anchors dueDate to Today
        await state.scheduleItem(id: "t1", dueDate: nil, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: .daily, now: today, calendar: cal)
        #expect(state.reminder(for: "t1")?.dueDate == today)
        #expect(state.reminder(for: "t1")?.recurrenceRule == .daily)

        // 2. scheduleItem with isSomeday: true clears both dueDate and recurrenceRule
        await state.scheduleItem(id: "t1", dueDate: today, hasDueTime: false, isEvening: false, isSomeday: true, recurrenceRule: .weekly, now: today, calendar: cal)
        #expect(state.reminder(for: "t1")?.dueDate == nil)
        #expect(state.reminder(for: "t1")?.recurrenceRule == nil)
        #expect(state.reminder(for: "t1")?.isSomeday == true)

        // 3. Deadline-only edit on unscheduled task does NOT force dueDate to Today
        await state.scheduleItem(id: "t2", dueDate: nil, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: nil, deadlineDate: deadline, now: today, calendar: cal)
        #expect(state.reminder(for: "t2")?.dueDate == nil)
        #expect(state.reminder(for: "t2")?.deadlineDate == deadline)
        #expect(state.reminder(for: "t2")?.recurrenceRule == nil)

        // 4. Batch scheduleItems updates multiple items in ONE Undo step & preserves full RecurrenceRule
        let customRule = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [.monday, .wednesday, .friday], end: .afterCount(6), calendar: cal)
        await state.scheduleItems(ids: ["t1", "t2"], dueDate: today, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: customRule, deadlineDate: deadline, now: today, calendar: cal)
        #expect(state.reminder(for: "t1")?.recurrenceRule == customRule)
        #expect(state.reminder(for: "t2")?.recurrenceRule == customRule)

        await state.undo()
        #expect(state.reminder(for: "t1")?.recurrenceRule == nil)
        #expect(state.reminder(for: "t1")?.isSomeday == true)
        #expect(state.reminder(for: "t2")?.dueDate == nil)
        #expect(state.reminder(for: "t2")?.deadlineDate == deadline)

        await state.redo()
        #expect(state.reminder(for: "t1")?.recurrenceRule == customRule)
        #expect(state.reminder(for: "t2")?.recurrenceRule == customRule)

        // 5. duplicateSelected preserves full RecurrenceRule
        state.selectSingle(id: "t1")
        await state.duplicateSelected()
        #expect(state.reminders.filter { $0.title == "周会" && $0.recurrenceRule == customRule }.count == 2)

        // 6. scheduleSelectedAnytime, scheduleSelectedSomeday, drop on smart list, and moveCopiedHere all clear recurrenceRule
        state.selectSingle(id: "t1")
        await state.scheduleSelectedAnytime()
        #expect(state.reminder(for: "t1")?.dueDate == nil)
        #expect(state.reminder(for: "t1")?.recurrenceRule == nil)

        await state.scheduleItem(id: "t1", dueDate: today, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: .monthly, now: today, calendar: cal)
        await state.scheduleSelectedSomeday()
        #expect(state.reminder(for: "t1")?.dueDate == nil)
        #expect(state.reminder(for: "t1")?.recurrenceRule == nil)

        await state.scheduleItem(id: "t1", dueDate: today, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: .yearly, now: today, calendar: cal)
        _ = await state.handleDrop(.tasks(["t1"]), ontoSmartList: .inbox)
        #expect(state.reminder(for: "t1")?.dueDate == nil)
        #expect(state.reminder(for: "t1")?.recurrenceRule == nil)

        await state.scheduleItem(id: "t2", dueDate: today, hasDueTime: false, isEvening: false, isSomeday: false, recurrenceRule: .weekdays, now: today, calendar: cal)
        state.copiedReminderIDs = ["t2"]
        state.selectedDestination = .smart(.someday)
        await state.moveCopiedHere()
        #expect(state.reminder(for: "t2")?.dueDate == nil)
        #expect(state.reminder(for: "t2")?.recurrenceRule == nil)
    }

    @Test func multiObserverTokensAddAndRemoveSafely() {
        let store = EventKitRemindersStore()
        let t1 = store.startObservingChanges {}
        let t2 = store.startObservingChanges {}
        #expect(t1 != t2)

        store.stopObservingChanges(t1)
        // Double remove and unknown token should be safe no-ops
        store.stopObservingChanges(t1)
        store.stopObservingChanges(UUID())
        store.stopObservingChanges(t2)
    }
}

@Suite("CalendarGridHelper Tests")
struct CalendarGridHelperTests {
    private var gmt8: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return cal
    }

    @Test func monthGridReturns35Or42CellsMondayFirst() {
        let cal = gmt8
        // Feb 2026: starts Sunday (leadingOffset 6), 28 days => 34 <= 35 => 35 cells
        let feb2026 = cal.date(from: DateComponents(year: 2026, month: 2, day: 15))!
        let feb2026Grid = CalendarGridHelper.monthGridDays(for: feb2026, calendar: cal)
        #expect(feb2026Grid.count == 35)
        #expect(cal.component(.weekday, from: feb2026Grid.first!) == 2) // Monday
        #expect(cal.component(.weekday, from: feb2026Grid.last!) == 1)  // Sunday

        // Aug 2026: starts Saturday (leadingOffset 5), 31 days => 36 > 35 => 42 cells
        let aug2026 = cal.date(from: DateComponents(year: 2026, month: 8, day: 10))!
        let aug2026Grid = CalendarGridHelper.monthGridDays(for: aug2026, calendar: cal)
        #expect(aug2026Grid.count == 42)
        #expect(cal.component(.weekday, from: aug2026Grid.first!) == 2)
        #expect(cal.component(.weekday, from: aug2026Grid.last!) == 1)
    }

    @Test func leapYearFeb2024VsNonLeapFeb2026() {
        let cal = gmt8
        let feb2024 = cal.date(from: DateComponents(year: 2024, month: 2, day: 10))!
        let feb2024Days = CalendarGridHelper.monthGridDays(for: feb2024, calendar: cal)
        let hasFeb29_2024 = feb2024Days.contains {
            cal.component(.year, from: $0) == 2024 &&
            cal.component(.month, from: $0) == 2 &&
            cal.component(.day, from: $0) == 29
        }
        #expect(hasFeb29_2024)

        let feb2026 = cal.date(from: DateComponents(year: 2026, month: 2, day: 10))!
        let feb2026Days = CalendarGridHelper.monthGridDays(for: feb2026, calendar: cal)
        let hasFeb29_2026 = feb2026Days.contains {
            cal.component(.month, from: $0) == 2 && cal.component(.day, from: $0) == 29
        }
        #expect(!hasFeb29_2026)
    }

    @Test func weekGridIsMondayToSunday() {
        let cal = gmt8
        // 2026-12-27 is Sunday -> week should start Mon 2026-12-21 and end Sun 2026-12-27
        let sunday = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 23, minute: 59))!
        let week = CalendarGridHelper.weekGridDays(containing: sunday, calendar: cal)
        #expect(week.count == 7)
        #expect(cal.component(.day, from: week.first!) == 21)
        #expect(cal.component(.weekday, from: week.first!) == 2) // Monday
        #expect(cal.component(.day, from: week.last!) == 27)
        #expect(cal.component(.weekday, from: week.last!) == 1)  // Sunday
    }
}

@Suite("MarkdownFormatter Tests")
struct MarkdownFormatterTests {
    @Test func wrapSelectionWrapUnwrapAndEmptyCaret() {
        let wrapped = MarkdownFormatter.wrapSelection(
            text: "hello world",
            selectedRange: NSRange(location: 6, length: 5),
            prefix: "**",
            suffix: "**"
        )
        #expect(wrapped.text == "hello **world**")
        #expect(wrapped.selectedRange == NSRange(location: 8, length: 5))

        // Unwrap when delimiters are immediately outside selection
        let unwrappedOuter = MarkdownFormatter.wrapSelection(
            text: wrapped.text,
            selectedRange: wrapped.selectedRange,
            prefix: "**",
            suffix: "**"
        )
        #expect(unwrappedOuter.text == "hello world")
        #expect(unwrappedOuter.selectedRange == NSRange(location: 6, length: 5))

        // Unwrap when delimiters are inside selection
        let unwrappedInner = MarkdownFormatter.wrapSelection(
            text: "hello **world**",
            selectedRange: NSRange(location: 6, length: 9),
            prefix: "**",
            suffix: "**"
        )
        #expect(unwrappedInner.text == "hello world")
        #expect(unwrappedInner.selectedRange == NSRange(location: 6, length: 5))

        // Empty selection inserts pair with caret inside
        let inserted = MarkdownFormatter.wrapSelection(
            text: "ab",
            selectedRange: NSRange(location: 1, length: 0),
            prefix: "`",
            suffix: "`"
        )
        #expect(inserted.text == "a``b")
        #expect(inserted.selectedRange == NSRange(location: 2, length: 0))
    }

    @Test func multiLineToggleLinePrefixAndCaretRestoration() {
        let text = "one\n\ntwo\nthree"
        let full = NSRange(location: 0, length: (text as NSString).length)
        let added = MarkdownFormatter.toggleLinePrefix(text: text, selectedRange: full, prefix: "- ")
        #expect(added.text == "- one\n\n- two\n- three")

        // Second toggle removes prefix from all non-empty lines
        let removed = MarkdownFormatter.toggleLinePrefix(
            text: added.text,
            selectedRange: added.selectedRange,
            prefix: "- "
        )
        #expect(removed.text == "one\n\ntwo\nthree")
        #expect(removed.selectedRange == NSRange(location: 0, length: (removed.text as NSString).length))

        // Single-line caret shifts right by prefix length on add, left on remove
        let singleAdd = MarkdownFormatter.toggleLinePrefix(
            text: "abc",
            selectedRange: NSRange(location: 2, length: 0),
            prefix: "- "
        )
        #expect(singleAdd.text == "- abc")
        #expect(singleAdd.selectedRange == NSRange(location: 4, length: 0))
    }

    @Test func indentAndOutdentLines() {
        let original = "alpha\nbeta"
        let sel = NSRange(location: 1, length: 7) // spans both lines
        let indented = MarkdownFormatter.indentLines(text: original, selectedRange: sel, indent: "  ")
        #expect(indented.text == "  alpha\n  beta")
        #expect(indented.selectedRange == NSRange(location: 3, length: 9))

        let outdented = MarkdownFormatter.outdentLines(text: indented.text, selectedRange: indented.selectedRange, indent: "  ")
        #expect(outdented.text == "alpha\nbeta")
        #expect(outdented.selectedRange == NSRange(location: 1, length: 7))

        // Tab and single-space outdent
        let tabOut = MarkdownFormatter.outdentLines(text: "\titem", selectedRange: NSRange(location: 3, length: 0))
        #expect(tabOut.text == "item")
        #expect(tabOut.selectedRange == NSRange(location: 2, length: 0))

        let oneSpaceOut = MarkdownFormatter.outdentLines(text: " item", selectedRange: NSRange(location: 2, length: 0))
        #expect(oneSpaceOut.text == "item")
        #expect(oneSpaceOut.selectedRange == NSRange(location: 1, length: 0))
    }
}

@MainActor
@Suite("Rollback, Undo/Redo, Drag Matrix & Multi-Window Tests")
struct ExpandedAppStateTests {
    private let calendar: Calendar
    private let now: Date

    init() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        self.calendar = cal
        self.now = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10, minute: 0))!
    }

    // MARK: - Store Rollback Paths

    @Test func rollbackPathsForItemMutations() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "t1", listID: "work", title: "原任务")]
        let state = AppState(store: store)
        await state.bootstrap()

        // toggleComplete rollback
        store.failUpdateIDs = ["t1"]
        store.failUpdateError = TestStoreError.boom("update failed")
        await state.toggleComplete(id: "t1")
        #expect(state.reminder(for: "t1")?.isCompleted == false)
        #expect(state.errorMessage?.contains("update failed") == true)

        // saveItem rollback
        var edited = state.reminder(for: "t1")!
        edited.title = "修改后"
        await state.saveItem(edited)
        #expect(state.reminder(for: "t1")?.title == "原任务")

        // deleteItem rollback
        // Moving to Trash is a reversible write on the existing reminder.
        store.failUpdateIDs = ["t1"]
        store.failUpdateError = TestStoreError.boom("delete failed")
        await state.deleteItem(id: "t1")
        #expect(state.reminder(for: "t1") != nil)
        #expect(state.errorMessage?.contains("delete failed") == true)
    }

    @Test func mergeProjectPartialFailureLeavesSourceIntact() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "p1", title: "工作/项目A"),
            ReminderList(id: "p2", title: "工作/项目B"),
        ]
        store.reminders = [
            ReminderItem(id: "m1", listID: "p1", title: "任务1"),
            ReminderItem(id: "m2", listID: "p1", title: "任务2"),
        ]
        store.failUpdateIDs = ["m2"]
        store.failUpdateError = TestStoreError.boom("m2 move failed")

        let state = AppState(store: store)
        await state.bootstrap()

        await state.mergeProject(sourceListID: "p1", intoTargetListID: "p2")
        #expect(state.projectList(for: "p1") != nil)
        #expect(state.errorMessage?.contains("合并失败") == true)
        #expect(state.reminder(for: "m2")?.listID == "p1")
        #expect(store.lists.contains(where: { $0.id == "p1" }))
    }

    @Test func renameAreaAndDeleteAreaRollbackOnFailure() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "p1", title: "工作/子项目"),
        ]
        store.reminders = [ReminderItem(id: "r1", listID: "p1", title: "任务")]

        let state = AppState(store: store)
        await state.bootstrap()

        // renameArea partial failure refreshes back to store truth
        store.failRenameListIDs = ["p1"]
        store.failRenameListError = TestStoreError.boom("rename failed")
        await state.renameArea(from: "工作", to: "事业", colorHex: "#FF0000")
        #expect(state.errorMessage?.contains("rename failed") == true)
        #expect(state.projectList(for: "p1")?.title == "工作/子项目")

        // deleteArea partial failure refreshes back to store truth
        store.failDeleteListIDs = ["p1"]
        store.failDeleteListError = TestStoreError.boom("delete list failed")
        await state.deleteArea(named: "工作")
        #expect(state.errorMessage?.contains("delete list failed") == true)
        #expect(state.projectList(for: "p1") != nil)
        #expect(state.reminder(for: "r1") != nil)
    }

    // MARK: - Real Undo / Redo Stack

    @Test func undoAndRedoAcrossAllMutationTypes() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "work", title: "任务A"),
            ReminderItem(id: "b", listID: "work", title: "任务B"),
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .area("工作")

        // Complete -> undo -> redo
        await state.toggleComplete(id: "a")
        #expect(state.reminder(for: "a")?.isCompleted == true)
        #expect(state.canUndo)
        await state.undo()
        #expect(state.reminder(for: "a")?.isCompleted == false)
        #expect(state.canRedo)
        await state.redo()
        #expect(state.reminder(for: "a")?.isCompleted == true)
        await state.undo()
        #expect(state.reminder(for: "a")?.isCompleted == false)

        // Cancel -> undo -> redo
        state.selectSingle(id: "a")
        await state.cancelSelected()
        #expect(state.reminder(for: "a")?.isCanceled == true)
        await state.undo()
        #expect(state.reminder(for: "a")?.isCanceled == false)
        #expect(state.reminder(for: "a")?.isCompleted == false)
        await state.redo()
        #expect(state.reminder(for: "a")?.isCanceled == true)
        await state.undo()

        // Schedule & deadline -> undo -> redo
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        await state.scheduleItem(id: "a", dueDate: tomorrow, hasDueTime: false, isEvening: false, isSomeday: false, recurrence: .weekly)
        #expect(state.reminder(for: "a")?.dueDate == tomorrow)
        await state.undo()
        #expect(state.reminder(for: "a")?.dueDate == nil)
        await state.redo()
        #expect(state.reminder(for: "a")?.dueDate == tomorrow)

        // Move -> undo -> redo
        await state.moveItem(id: "a", toListID: "inbox")
        #expect(state.reminder(for: "a")?.listID == "inbox")
        await state.undo()
        #expect(state.reminder(for: "a")?.listID == "work")
        await state.redo()
        #expect(state.reminder(for: "a")?.listID == "inbox")
        await state.undo()

        // Tag ops -> undo -> redo
        state.selectSingle(id: "a")
        await state.ensureTagOnSelected("重点")
        #expect(state.reminder(for: "a")?.tags.contains("重点") == true)
        await state.undo()
        #expect(state.reminder(for: "a")?.tags.contains("重点") == false)
        await state.redo()
        #expect(state.reminder(for: "a")?.tags.contains("重点") == true)

        // Duplicate -> undo -> redo
        let countBeforeDup = state.reminders.count
        await state.duplicateSelected()
        #expect(state.reminders.count == countBeforeDup + 1)
        await state.undo()
        #expect(state.reminders.count == countBeforeDup)
        await state.redo()
        #expect(state.reminders.count == countBeforeDup + 1)
        await state.undo()

        // Delete -> undo (re-create) -> redo (delete again)
        await state.deleteItem(id: "b")
        #expect(state.reminder(for: "b") == nil)
        await state.undo()
        let restoredB = state.reminders.first { $0.title == "任务B" }
        #expect(restoredB != nil)
        await state.redo()
        #expect(state.reminders.contains { $0.title == "任务B" } == false)

        // Multi-item batch op (complete all visible after restoring b)
        await state.undo()
        state.selectedDestination = .area("工作")
        state.selectAllVisible()
        #expect(state.activeSelectedIDs.count == 2)
        await state.toggleCompleteSelected()
        #expect(state.reminders.allSatisfy { $0.isCompleted })
        await state.undo()
        #expect(state.reminders.allSatisfy { !$0.isCompleted })
        await state.redo()
        #expect(state.reminders.allSatisfy { $0.isCompleted })
    }

    // MARK: - Progress, Internal Tags, StartDate & Tag Helpers

    @Test func progressExcludesCanceledAndClampsPercentage() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "p200", title: "工作/大项目"),
            ReminderList(id: "pEmpty", title: "工作/空项目"),
        ]
        var items: [ReminderItem] = []
        // 199 completed + 1 open + 1 canceled => total 200, completed 199 => 99%
        for i in 0..<199 {
            items.append(ReminderItem(id: "d\(i)", listID: "p200", title: "Done \(i)", isCompleted: true))
        }
        items.append(ReminderItem(id: "open1", listID: "p200", title: "Open"))
        items.append(ReminderItem(id: "cancel1", listID: "p200", title: "Canceled", tags: ["canceled"], isCompleted: true))
        store.reminders = items

        let state = AppState(store: store)
        await state.bootstrap()
        #expect(state.listProgress(for: "p200") == (199, 200))
        #expect(state.listCompletionPercentage(for: "p200") == 99)

        // 200/200 => 100%
        await state.toggleComplete(id: "open1")
        #expect(state.listCompletionPercentage(for: "p200") == 100)

        // 1/200 => 1%
        store.reminders = [ReminderItem(id: "onlyDone", listID: "p200", title: "Done", isCompleted: true)] +
            (0..<199).map { ReminderItem(id: "o\($0)", listID: "p200", title: "Open \($0)") }
        await state.refresh()
        #expect(state.listCompletionPercentage(for: "p200") == 1)
        #expect(state.listCompletionPercentage(for: "pEmpty") == 0)
    }

    @Test func internalTagsHiddenAndStartDateOnlyAndEnsureTagAndBestDestination() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart)!
        store.reminders = [
            ReminderItem(
                id: "s1",
                listID: "work",
                title: "仅开始日期今天",
                tags: ["someday", "anytime", "今晚", "evening", "canceled", "已取消", "用户标签"],
                startDate: todayStart
            ),
            ReminderItem(
                id: "s2",
                listID: "work",
                title: "仅开始日期明天",
                tags: ["规划"],
                startDate: tomorrowStart
            ),
            ReminderItem(
                id: "s3",
                listID: "work",
                title: "已完成今天",
                dueDate: todayStart,
                isCompleted: true
            ),
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .area("工作")

        let s1 = state.reminder(for: "s1")!
        #expect(s1.displayTags == ["用户标签"])
        #expect(Set(state.allKnownTags) == ["用户标签", "规划"])
        #expect(Set(state.availableTagsForCurrentView(now: now, calendar: calendar)) == ["用户标签", "规划"])

        // startDate-only in Today / Upcoming / Calendar
        #expect(state.todayEveningReminders(now: now, calendar: calendar).contains { $0.id == "s1" })
        #expect(state.upcomingSections(now: now, calendar: calendar).flatMap(\.items).contains { $0.id == "s2" })
        #expect(state.reminders(onDay: todayStart, includeCompleted: false, calendar: calendar).map(\.id) == ["s1"])
        #expect(state.reminders(onDay: tomorrowStart, includeCompleted: false, calendar: calendar).map(\.id) == ["s2"])

        // isDueToday excludes completed
        #expect(state.reminder(for: "s3")?.isDueToday(now: now, calendar: calendar) == false)

        // ensureTagOnSelected never removes existing tag (case-insensitive)
        state.selectSingle(id: "s1")
        await state.ensureTagOnSelected("用户标签")
        #expect(state.reminder(for: "s1")?.tags.contains("用户标签") == true)
        await state.ensureTagOnSelected("新标签")
        #expect(state.reminder(for: "s1")?.tags.contains("新标签") == true)

        // bestDestination(forTag:): single non-inbox area resolves to that area
        #expect(state.bestDestination(forTag: "用户标签", now: now, calendar: calendar) == .area("工作"))
        #expect(state.bestDestination(forTag: "规划", now: now, calendar: calendar) == .area("工作"))

        // When a tag is on inbox items (or spans multiple areas), falls back to .today / .upcoming
        store.reminders.append(ReminderItem(id: "s4", listID: "inbox", title: "收件箱今天", tags: ["用户标签"], dueDate: todayStart))
        store.reminders.append(ReminderItem(id: "s5", listID: "inbox", title: "收件箱明天", tags: ["规划"], dueDate: tomorrowStart))
        await state.refresh()
        #expect(state.bestDestination(forTag: "用户标签", now: now, calendar: calendar) == .smart(.today))
        #expect(state.bestDestination(forTag: "规划", now: now, calendar: calendar) == .smart(.upcoming))
    }

    // MARK: - Full Drag & Drop Matrix

    @Test func dragPayloadJSONCommasAndLegacyFallback() {
        let withCommas = DragPayload.tasks(["id,1", "id,2", "normal"])
        let encoded = withCommas.encoded
        #expect(encoded.hasPrefix("{"))
        #expect(DragPayload.parse(encoded) == withCommas)

        let project = DragPayload.project("proj,with,comma")
        #expect(DragPayload.parse(project.encoded) == project)

        // Legacy fallback
        #expect(DragPayload.parse("things-tasks:a, b, c") == .tasks(["a", "b", "c"]))
        #expect(DragPayload.parse("things-project:p1") == .project("p1"))
        #expect(DragPayload.parse("{\"kind\":\"tasks\",\"ids\":[]}") == nil)
        #expect(DragPayload.parse("{\"kind\":\"project\",\"id\":\"  \"}") == nil)
    }

    @Test func fullDragAndDropSmartListAreaProjectCalendarMatrix() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "life", title: "生活"),
            ReminderList(id: "pA", title: "工作/项目A"),
            ReminderList(id: "pB", title: "工作/项目B"),
            ReminderList(id: "pL", title: "生活/读书"),
        ]
        let todayStart = calendar.startOfDay(for: now)
        store.reminders = [
            ReminderItem(id: "t1", listID: "work", title: "任务1", tags: ["今晚"], dueDate: todayStart),
            ReminderItem(id: "t2", listID: "pA", title: "A任务"),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        // SmartList rejects .project payload
        #expect(await state.handleDrop(.project("pA"), ontoSmartList: .today, now: now, calendar: calendar) == false)

        // .inbox clears due/tags and moves to inbox
        #expect(await state.handleDrop(.tasks(["t1"]), ontoSmartList: .inbox, now: now, calendar: calendar))
        #expect(state.reminder(for: "t1")?.listID == "inbox")
        #expect(state.reminder(for: "t1")?.dueDate == nil)

        // .upcoming schedules tomorrow
        #expect(await state.handleDrop(.tasks(["t1"]), ontoSmartList: .upcoming, now: now, calendar: calendar))
        #expect(state.reminder(for: "t1")?.isUpcoming(now: now, calendar: calendar) == true)

        // .anytime clears due & marks explicit anytime when in inbox
        #expect(await state.handleDrop(.tasks(["t1"]), ontoSmartList: .anytime, now: now, calendar: calendar))
        #expect(state.reminder(for: "t1")?.dueDate == nil)
        #expect(state.reminder(for: "t1")?.isAnytimeExplicit == true)

        // .someday marks someday
        #expect(await state.handleDrop(.tasks(["t1"]), ontoSmartList: .someday, now: now, calendar: calendar))
        #expect(state.reminder(for: "t1")?.isSomeday == true)

        // .logbook completes with undo
        #expect(await state.handleDrop(.tasks(["t1"]), ontoSmartList: .logbook, now: now, calendar: calendar))
        #expect(state.reminder(for: "t1")?.isCompleted == true)
        await state.undo()
        #expect(state.reminder(for: "t1")?.isCompleted == false)

        // ontoArea stale ID safety: MUST NOT create empty list
        let listCountBeforeStale = state.lists.count
        #expect(await state.handleDrop(.tasks(["nonexistent-id"]), ontoArea: "新建空分区") == false)
        #expect(state.lists.count == listCountBeforeStale)
        #expect(state.areaGroup(named: "新建空分区") == nil)

        // ontoProject self-drop rejected
        #expect(await state.handleDrop(.project("pA"), ontoProject: "pA") == false)

        // ontoProject cross-area move changes prefix directly (no merge prompt)
        #expect(await state.handleDrop(.project("pL"), ontoProject: "pA"))
        #expect(state.pendingMergeRequest == nil)
        #expect(state.projectList(for: "pL")?.title == "工作/读书")

        // ontoProject same-area sets pendingMergeRequest; cancel leaves intact; confirm merges
        #expect(await state.handleDrop(.project("pA"), ontoProject: "pB"))
        #expect(state.pendingMergeRequest?.sourceListID == "pA")
        state.cancelPendingMerge()
        #expect(state.pendingMergeRequest == nil)
        #expect(state.projectList(for: "pA") != nil)

        #expect(await state.handleDrop(.project("pA"), ontoProject: "pB"))
        await state.confirmPendingMerge()
        #expect(state.projectList(for: "pA") == nil)
        #expect(state.reminder(for: "t2")?.listID == "pB")

        // ontoCalendarDay clears #今晚 and someday
        var eveningItem = state.reminder(for: "t1")!
        eveningItem.setEveningTag(true)
        eveningItem.setSomeday(true)
        await state.saveItem(eveningItem)
        let targetDay = calendar.date(byAdding: .day, value: 3, to: todayStart)!
        #expect(await state.handleDrop(.tasks(["t1"]), ontoCalendarDay: targetDay, calendar: calendar))
        #expect(state.reminder(for: "t1")?.hasEveningTag == false)
        #expect(state.reminder(for: "t1")?.isSomeday == false)
        #expect(calendar.isDate(state.reminder(for: "t1")!.dueDate!, inSameDayAs: targetDay))
    }

    // MARK: - Calendar Grouped By Day & Create Task

    @Test func remindersGroupedByDayAndCreateTaskOnDay() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let dec1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let nov28 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28))! // within -7 days
        let jan10 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!  // within +14 days
        let oct1 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!   // out of range
        store.reminders = [
            ReminderItem(id: "d1", listID: "inbox", title: "12月任务", dueDate: dec1),
            ReminderItem(id: "d2", listID: "inbox", title: "11月底", dueDate: nov28, isCompleted: true),
            ReminderItem(id: "d3", listID: "inbox", title: "1月初", dueDate: jan10),
            ReminderItem(id: "d4", listID: "inbox", title: "太早", dueDate: oct1),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        let withCompleted = state.remindersGroupedByDay(forMonthContaining: dec1, includeCompleted: true, calendar: calendar)
        #expect(withCompleted[calendar.startOfDay(for: dec1)]?.map(\.id) == ["d1"])
        #expect(withCompleted[calendar.startOfDay(for: nov28)]?.map(\.id) == ["d2"])
        #expect(withCompleted[calendar.startOfDay(for: jan10)]?.map(\.id) == ["d3"])
        #expect(withCompleted[calendar.startOfDay(for: oct1)] == nil)

        let openOnly = state.remindersGroupedByDay(forMonthContaining: dec1, includeCompleted: false, calendar: calendar)
        #expect(openOnly[calendar.startOfDay(for: nov28)] == nil)

        await state.createTask(onDay: jan10, calendar: calendar)
        #expect(state.calendarSelectedDate == calendar.startOfDay(for: jan10))
        #expect(state.selectedReminderID != nil)
        #expect(state.expandedReminderID == state.selectedReminderID)
    }

    // MARK: - Multi-Window, Observer Deinit, Navigation & Ordering

    @Test func observerUnsubscribesOnAppStateDeinitAndBridgeSyncsAcrossWindows() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        let sharedBridge = SharedAppBridge()

        do {
            let ephemeral = AppState(store: store, bridge: sharedBridge)
            await ephemeral.bootstrap()
            #expect(store.activeObserverCount == 1)
        }
        // After ephemeral AppState deinits, observer token must be unsubscribed
        #expect(store.activeObserverCount == 0)
        // Must not crash
        store.simulateExternalChange()

        let win1 = AppState(store: store, bridge: sharedBridge)
        let win2 = AppState(store: store, bridge: sharedBridge)
        await win1.bootstrap()
        await win2.bootstrap()
        #expect(store.activeObserverCount == 2)

        win1.copiedReminderIDs = ["r1", "r2"]
        #expect(win2.copiedReminderIDs == ["r1", "r2"])

        win1.toggleAreaCollapsed("工作")
        #expect(win2.collapsedAreaIDs.contains("工作"))
        win2.toggleAreaCollapsed("工作")
        #expect(!win1.collapsedAreaIDs.contains("工作"))
    }

    @Test func selectionAnchorShrinkGoForwardAndReordering() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "life", title: "生活"),
            ReminderList(id: "study", title: "学习"),
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "work", title: "A", creationDate: now),
            ReminderItem(id: "b", listID: "work", title: "B", creationDate: now.addingTimeInterval(-60)),
            ReminderItem(id: "c", listID: "work", title: "C", creationDate: now.addingTimeInterval(-120)),
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .area("工作")

        // selectionAnchorID shrink-on-reverse
        state.selectSingle(id: "a")
        state.extendSelection(delta: 1) // a, b
        state.extendSelection(delta: 1) // a, b, c
        #expect(state.activeSelectedIDs == ["a", "b", "c"])
        state.extendSelection(delta: -1) // shrinks back to a, b
        #expect(state.activeSelectedIDs == ["a", "b"])
        state.extendSelection(delta: -1) // shrinks back to a
        #expect(state.activeSelectedIDs == ["a"])

        // goBack + goForward
        state.selectedDestination = .smart(.today)
        state.selectedDestination = .smart(.upcoming)
        state.goBack()
        #expect(state.selectedDestination == .smart(.today))
        #expect(state.canGoForward)
        state.goForward()
        #expect(state.selectedDestination == .smart(.upcoming))
        #expect(!state.canGoForward)

        // New navigation clears forward stack
        state.goBack()
        state.selectedDestination = .smart(.someday)
        #expect(!state.canGoForward)

        // moveSelectedOrder & reorderTask
        state.selectedDestination = .area("工作")
        state.selectSingle(id: "b")
        state.moveSelectedOrder(delta: -1)
        #expect(state.areaDirectTasks(for: "工作").map(\.id) == ["b", "a", "c"])

        state.reorderTask(id: "c", beforeID: "b")
        #expect(state.areaDirectTasks(for: "工作").map(\.id) == ["c", "b", "a"])

        // reorderArea
        let initialAreas = state.areaGroups.map(\.name)
        let last = initialAreas.last!
        let first = initialAreas.first!
        state.reorderArea(named: last, before: first)
        #expect(state.areaGroups.first?.name == last)
    }
}
