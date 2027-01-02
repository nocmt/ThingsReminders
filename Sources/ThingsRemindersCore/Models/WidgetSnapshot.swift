import Foundation

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Row: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let link: String
        public let date: Date
        public let timed: Bool
        public let writable: Bool
    }

    public let day: Date
    public let pending: Int
    public let tasks: [Row]
    public let completed: Int
    public let focusMinutes: Int
    public let pomodoros: Int

    public func removingCompleted(_ id: String, now: Date, calendar: Calendar = .current) -> Self {
        guard tasks.contains(where: { $0.id == id }) else { return self }
        return Self(day: day, pending: max(0, pending - 1), tasks: tasks.filter { $0.id != id },
                    completed: completed + (calendar.isDate(day, inSameDayAs: now) ? 1 : 0),
                    focusMinutes: focusMinutes, pomodoros: pomodoros)
    }

    public static var location: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WorkspaceGroup") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Today-v1.json")
    }

    public static func read(at url: URL) throws -> [WidgetSnapshot] {
        try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
    }

    public static func write(_ days: [Self], at url: URL) throws -> Bool {
        if (try? read(at: url)) == days { return false }
        try JSONEncoder().encode(days).write(to: url, options: .atomic)
        return true
    }
}

#if !WIDGET_EXTENSION
extension AppState {
    public func widgetDays(now: Date = Date(), calendar: Calendar = .current) -> [WidgetSnapshot] {
        let first = calendar.startOfDay(for: now)
        let history = reminders.filter { $0.isCompleted && !$0.isCanceled }
        return (0..<3).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            let today = todayDaytimeReminders(now: day, calendar: calendar) + todayEveningReminders(now: day, calendar: calendar)
            let rows = today.prefix(8).compactMap { item -> WidgetSnapshot.Row? in
                guard let due = item.effectiveScheduleDate else { return nil }
                return WidgetSnapshot.Row(id: item.id, title: item.title, link: item.taskLink, date: due,
                                          timed: item.hasDueTime, writable: list(for: item.listID)?.allowsContentModifications == true)
            }
            let finished = history.filter { item in
                guard let date = item.completionDate else { return false }
                return calendar.isDate(date, inSameDayAs: day)
            }
            let summary = focusTodaySummary(now: day, calendar: calendar)
            return WidgetSnapshot(day: day, pending: today.count, tasks: rows, completed: finished.count,
                                  focusMinutes: Int(summary.duration / 60), pomodoros: summary.pomodoroCount)
        }
    }
}
#endif
