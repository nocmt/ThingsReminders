import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor struct WidgetSnapshotTests {
    @Test func timelineAndCompletion() async throws {
        let store = MockRemindersStore()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        store.lists = [ReminderList(id: "a", title: "工作", isDefault: true)]
        store.reminders = [
            ReminderItem(id: "1", listID: "a", title: "逾期", dueDate: yesterday),
            ReminderItem(id: "2", listID: "a", title: "今天", notesBody: "private", dueDate: today),
            ReminderItem(id: "3", listID: "a", title: "明天", dueDate: tomorrow),
            ReminderItem(id: "4", listID: "a", title: "已完成", isCompleted: true, completionDate: today)
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        let snapshots = state.widgetDays(now: today)
        #expect(snapshots.count == 3)
        let current = try #require(snapshots.first)
        #expect(Set(current.tasks.map(\.id)) == ["1","2"])
        #expect(current.pending == 2 && current.completed == 1)
        let next = try #require(snapshots.dropFirst().first)
        #expect(next.pending == 3 && next.completed == 0)
        let updated = current.removingCompleted("1", now: today)
        #expect(updated.pending == 1 && updated.completed == 2)
        #expect(updated.removingCompleted("1", now: today) == updated)
        #expect(next.removingCompleted("1", now: today).completed == 0)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try WidgetSnapshot.write(snapshots, at: file))
        #expect(try !WidgetSnapshot.write(snapshots, at: file))
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(!content.contains("private"))
    }
}
