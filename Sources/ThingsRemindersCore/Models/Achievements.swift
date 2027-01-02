import Foundation

public struct AchievementSummary {
    public struct Medal: Identifiable {
        public let id: String
        public let symbol: String
        public let unit: String
        public let value: Int
        public let goals: [Int]
        public var rank: Int { goals.prefix { value >= $0 }.count }
        public var target: Int? { goals.dropFirst(rank).first }
    }

    public static let levels = [0, 50, 150, 300, 600, 1000, 2000, 4000, 7000, 12000, 20000, 35000]
    public let created: Int
    public let completed: Int
    public let onTime: Int
    public let overdue: Int
    public let medals: [Medal]
    public var score: Int { max(0, created + 5 * completed + 2 * onTime - 2 * overdue) }
    public var level: Int { Self.levels.prefix { score >= $0 }.count }
    public var next: Int? { Self.levels.dropFirst(level).first }

    public init(items: [ReminderItem], sessions: [FocusSession], days: Int, now: Date = Date(), calendar: Calendar = .current) {
        let eligible = items.filter { !$0.isCanceled }
        created = eligible.filter { ($0.creationDate ?? .distantFuture) <= now }.count
        let finished = eligible.filter { $0.isCompleted && ($0.completionDate ?? .distantFuture) <= now }
        completed = finished.count
        func late(_ item: ReminderItem, at date: Date) -> Bool? {
            guard let due = item.dueDate ?? item.deadlineDate else { return nil }
            if item.hasDueTime && item.dueDate != nil {
                return calendar.compare(date, to: due, toGranularity: .minute) == .orderedDescending
            }
            return calendar.compare(date, to: due, toGranularity: .day) == .orderedDescending
        }
        onTime = finished.filter { late($0, at: $0.completionDate ?? now) == false }.count
        overdue = eligible.filter { !$0.isCompleted && !$0.isSomeday && late($0, at: now) == true }.count
        let counts = Dictionary(grouping: finished) { calendar.startOfDay(for: $0.completionDate ?? now) }
        let credited = counts.values.reduce(0) { $0 + min(50, $1.count) }
        let seconds = sessions.filter { $0.duration >= 300 && $0.endedAt <= now }.reduce(0) { $0 + $1.duration }
        medals = [
            Medal(id: "日积月累", symbol: "sunrise.fill", unit: "天", value: days, goals: [3,7,21,50,200,1000]),
            Medal(id: "说到做到", symbol: "checkmark.seal.fill", unit: "项", value: credited, goals: [5,10,50,200,1000,5000]),
            Medal(id: "全神贯注", symbol: "timer", unit: "分钟", value: Int(seconds / 60), goals: [25,100,500,2000,10000,50000])
        ]
    }

    public static func recordVisit(at date: Date, defaults: UserDefaults = .standard) -> Int {
        let key = "achievements.visitDays"
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        var visits = Set(defaults.stringArray(forKey: key) ?? [])
        if visits.insert(day).inserted { defaults.set(visits.sorted(), forKey: key) }
        return visits.count
    }
}
