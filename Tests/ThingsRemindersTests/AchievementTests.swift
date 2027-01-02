import Foundation
import Testing
@testable import ThingsRemindersCore

struct AchievementTests {
    @Test func visitsOnlyCountOncePerDay() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let now = Date()
        for _ in 0..<2 { #expect(AchievementSummary.recordVisit(at: now, defaults: defaults) == 1) }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        #expect(AchievementSummary.recordVisit(at: tomorrow, defaults: defaults) == 2)
    }

    @Test func limitsAndExclusions() {
        let now = Date()
        var items = (0..<55).map { ReminderItem(id: String($0), listID: "a", title: "任务", dueDate: now,
            isCompleted: true, completionDate: now, creationDate: now) }
        items.append(ReminderItem(id: "x", listID: "a", title: "放弃", tags: ["已取消"], isCompleted: true, completionDate: now))
        items.append(ReminderItem(id: "y", listID: "a", title: "逾期", dueDate: now.addingTimeInterval(-172800)))
        let sessions = [200, 1500].map { FocusSession(taskID: nil, taskTitle: "", mode: .stopwatch,
            startedAt: now.addingTimeInterval(-Double($0)), endedAt: now, duration: Double($0), completed: false) }
        let result = AchievementSummary(items: items, sessions: sessions, days: 3, now: now)
        #expect(result.score == 438)
        #expect(result.medals.map(\.value) == [3, 50, 25])
        #expect(result.medals.map(\.rank) == [1, 3, 1])
        #expect(result.level == 4)
    }
}
