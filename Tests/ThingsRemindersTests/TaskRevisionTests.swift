import EventKit
import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor struct TaskRevisionTests {
    @Test func alertRangesRespectEndTimeAndAllDayDates() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let now = today.addingTimeInterval(36000)
        let start = today.addingTimeInterval(-3600)
        let end = now.addingTimeInterval(3600)
        let timed = ReminderItem(id: "range", listID: "a", title: "跨天", dueDate: end, hasDueTime: true, startDate: start)
        #expect(!timed.isAlertOverdue(at: now))
        #expect(!timed.isAlertOverdue(at: end))
        #expect(timed.isAlertOverdue(at: end.addingTimeInterval(60)))
        let allDay = ReminderItem(id: "days", listID: "a", title: "全天", dueDate: today, startDate: start)
        #expect(!allDay.isAlertOverdue(at: now))
        #expect(allDay.isAlertOverdue(at: calendar.date(byAdding: .day, value: 1, to: now)!))
    }

    @Test func pastePreservesDecimalAndVersionPrefixes() {
        let input = "1. 规划\n  - 1.1.2 发布\n2、复盘\n3.5 小时"
        let rows = TaskPaste(input, location: .unfiled).rows
        #expect(rows.map(\.title) == ["规划", "1.1.2 发布", "复盘", "3.5 小时"])
        #expect(rows[1].parent == 0)
    }

    @Test func focusOnlyReportAndBreaks() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "工作", isDefault: true)]
        store.reminders = [ReminderItem(id: "a", listID: "inbox", title: "准备")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        let end = Date()
        state.focusPomodoroMinutes = 25
        state.startFocus(taskID: "a", mode: .pomodoro, now: end.addingTimeInterval(-1500))
        state.tickFocus(now: end)
        #expect(state.breakUntil != nil)
        #expect(state.focusSessions.count == 1)
        #expect(state.focusSessions.first?.duration == 1500)
        var options = WeeklyMarkdownReport.Options(year: Calendar.current.component(.year, from: end))
        options.includeFocus = true
        let report = WeeklyMarkdownReport(items: [], lists: store.lists, options: options, sessions: state.focusSessions)
        #expect(report.count == 0 && report.weekCount == 1)
        #expect(report.markdown.contains("25 分钟"))
        let text = try report.updating(report.markdown)
        #expect(text.contains("25 分钟"))
    }

    @Test func rescheduleTwoAlertsAndRemove() throws {
        let eventStore = EKEventStore()
        let reminder = EKReminder(eventStore: eventStore)
        let start = Calendar.current.dateInterval(of: .minute, for: Date())!.start
        let end = start.addingTimeInterval(3600)
        EventKitRemindersStore.applySchedule(to: reminder, dueDate: end, hasDueTime: true,
            startDate: start, recurrence: .none, alertMinutes: [15, -1])
        let times = reminder.alarms?.compactMap(\.absoluteDate).sorted()
        #expect(times == [start.addingTimeInterval(-900), end])
        EventKitRemindersStore.applySchedule(to: reminder, dueDate: end, hasDueTime: true,
            startDate: start, recurrence: .none, previousDueDate: end, previousHasDueTime: true, alertMinutes: [])
        #expect(reminder.alarms?.isEmpty ?? true)
    }

    @Test func singleOccurrenceAndUndo() async throws {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "默认", isDefault: true)]
        let today = Calendar.current.startOfDay(for: Date())
        let source = ReminderItem(id: "r", listID: "inbox", title: "周会", dueDate: today, recurrenceRule: .weekly)
        store.reminders = [source]
        let state = AppState(store: store)
        await state.bootstrap()
        await state.advanceOccurrence(id: "r", movingCurrentTo: .day(today.addingTimeInterval(86400)))
        #expect(store.reminders.count == 2)
        #expect(state.reminder(for: "r")?.dueDate == Calendar.current.date(byAdding: .day, value: 7, to: today))
        await state.undo()
        #expect(store.reminders == [source])
    }

    @Test func linkAndRevision() async throws {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "默认", isDefault: true)]
        let item = ReminderItem(id: "abc", externalID: "中文/+?=a", listID: "inbox", title: "准备发布")
        store.reminders = [item]
        let state = AppState(store: store)
        await state.bootstrap()
        let links = NotesLinkDetector.detectLinks(in: "[发布](\(item.taskLink))\n\(item.taskLink)")
        #expect(links.count == 2)
        await state.openTaskLink(try #require(links.first?.url))
        #expect(state.selectedReminderID == item.id)
        state.expandedReminderID = nil
        let saved = await state.applyRevision(.checklist, text: "构建\n构建\n公证", to: item)
        #expect(saved && state.reminder(for: item.id)?.checklist.count == 2)
        let stale = await state.applyRevision(.notes, text: "旧内容", to: item)
        #expect(!stale)
        await state.undo()
        let added = await state.applyRevision(.subtasks, text: "构建\n公证", to: item)
        #expect(added && state.directSubtasks(of: item.id).count == 2)
        await state.undo()
        #expect(state.directSubtasks(of: item.id).isEmpty)
    }

    @Test func pasteUndoAndRedo() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "默认", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()
        await state.createTasksFromClipboardText("1. 准备发布\n  - [ ] 测试\n  - [x] 检查")
        #expect(store.reminders.count == 3)
        await state.undo()
        #expect(store.reminders.isEmpty)
        await state.redo()
        let parent = store.reminders.first { $0.title == "准备发布" }
        #expect(state.directSubtasks(of: parent?.id ?? "").count == 2)
    }
}
