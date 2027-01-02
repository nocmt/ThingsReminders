import Foundation

public enum RecurrenceWeekday: Int, CaseIterable, Codable, Sendable, Identifiable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7

    public var id: Int { rawValue }

    public var shortName: String {
        switch self {
        case .sunday: return "日"
        case .monday: return "一"
        case .tuesday: return "二"
        case .wednesday: return "三"
        case .thursday: return "四"
        case .friday: return "五"
        case .saturday: return "六"
        }
    }

    public var fullName: String {
        "周\(shortName)"
    }

    public static let mondayFirstOrder: [RecurrenceWeekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]
    public static let weekdaysOnly: [RecurrenceWeekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday
    ]
    public static let weekendsOnly: [RecurrenceWeekday] = [
        .saturday, .sunday
    ]
}

public enum RecurrenceEnd: Hashable, Codable, Sendable {
    case never
    case onDate(Date)
    case afterCount(Int)
}

public struct RecurrenceRule: Hashable, Codable, Sendable {
    public var frequency: RecurrenceFrequency
    public var interval: Int
    public var weekdays: [RecurrenceWeekday]
    public var end: RecurrenceEnd

    private static let endDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    public init(
        frequency: RecurrenceFrequency,
        interval: Int = 1,
        weekdays: [RecurrenceWeekday] = [],
        end: RecurrenceEnd = .never,
        calendar: Calendar = .current
    ) {
        self.frequency = frequency
        self.interval = max(1, interval)
        if frequency == .weekly && !weekdays.isEmpty {
            let unique = Set(weekdays)
            self.weekdays = RecurrenceWeekday.mondayFirstOrder.filter { unique.contains($0) }
        } else {
            self.weekdays = []
        }
        switch end {
        case .never:
            self.end = .never
        case .onDate(let date):
            self.end = .onDate(calendar.startOfDay(for: date))
        case .afterCount(let count):
            self.end = .afterCount(max(1, count))
        }
    }

    public static let daily = RecurrenceRule(frequency: .daily)
    public static let weekdays = RecurrenceRule(frequency: .weekly, interval: 1, weekdays: RecurrenceWeekday.weekdaysOnly)
    public static let weekends = RecurrenceRule(frequency: .weekly, interval: 1, weekdays: RecurrenceWeekday.weekendsOnly)
    public static let weekly = RecurrenceRule(frequency: .weekly)
    public static let biweekly = RecurrenceRule(frequency: .weekly, interval: 2)
    public static let monthly = RecurrenceRule(frequency: .monthly)
    public static let yearly = RecurrenceRule(frequency: .yearly)

    public var isEffectivelyNone: Bool {
        frequency == .none
    }

    public var baseDisplayName: String {
        switch frequency {
        case .none:
            return "不重复"
        case .daily:
            return interval == 1 ? "每天" : "每 \(interval) 天"
        case .weekly:
            if interval == 1 && weekdays == RecurrenceWeekday.weekdaysOnly {
                return "每个工作日"
            }
            if interval == 1 && weekdays == RecurrenceWeekday.weekendsOnly {
                return "每周末"
            }
            let dayText = weekdays.map(\.shortName).joined(separator: "、")
            if interval == 1 {
                return weekdays.isEmpty ? "每周" : "每周\(dayText)"
            }
            return weekdays.isEmpty ? "每 \(interval) 周" : "每 \(interval) 周（周\(dayText)）"
        case .monthly:
            return interval == 1 ? "每月" : "每 \(interval) 个月"
        case .yearly:
            return interval == 1 ? "每年" : "每 \(interval) 年"
        }
    }

    public var displayDescription: String {
        let base = baseDisplayName
        guard !isEffectivelyNone else { return base }
        switch end {
        case .never:
            return base
        case .onDate(let date):
            return "\(base) · 截至 \(Self.endDateFormatter.string(from: date))"
        case .afterCount(let count):
            return "\(base) · 共 \(count) 次"
        }
    }
}

public enum RecurrenceFrequency: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case daily
    case weekly
    case monthly
    case yearly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }

    public var unitName: String {
        switch self {
        case .none: return ""
        case .daily: return "天"
        case .weekly: return "周"
        case .monthly: return "个月"
        case .yearly: return "年"
        }
    }
}

/// Priority values match Apple EventKit's `EKReminder.priority` specification:
/// 0 = none, 1 = high, 5 = medium, 9 = low.
public enum TaskPriority: Int, CaseIterable, Codable, Sendable, Identifiable {
    case none = 0
    case high = 1
    case medium = 5
    case low = 9

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        }
    }

    public var symbolText: String {
        switch self {
        case .none: return ""
        case .high: return "!!!"
        case .medium: return "!!"
        case .low: return "!"
        }
    }

    public static func fromEventKit(_ value: Int) -> TaskPriority {
        switch value {
        case 1...4: return .high
        case 5: return .medium
        case 6...9: return .low
        default: return .none
        }
    }
}

public struct ChecklistItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var isCompleted: Bool

    public init(id: UUID = UUID(), title: String, isCompleted: Bool = false) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
    }

    public static func reordering(_ items: [ChecklistItem], moving sourceID: UUID,
                                  after targetID: UUID) -> [ChecklistItem] {
        guard sourceID != targetID,
              let sourceIndex = items.firstIndex(where: { $0.id == sourceID }) else { return items }
        var reordered = items
        let moved = reordered.remove(at: sourceIndex)
        guard let targetIndex = reordered.firstIndex(where: { $0.id == targetID }) else { return items }
        reordered.insert(moved, at: targetIndex + 1)
        return reordered
    }
}

public struct ReminderItem: Identifiable, Hashable, Sendable {
    public let id: String
    public var externalID: String
    public var parentReminderID: String?
    public var listID: String
    public var title: String
    public var notesBody: String
    public var checklist: [ChecklistItem]
    public var tags: [String]
    public var dueDate: Date?
    /// Minutes before start. -1 means end of a timed range. nil uses the system default.
    public var alertMinutes: [Int]? = nil
    public var hasDueTime: Bool
    public var startDate: Date?
    public var deadlineDate: Date?
    public var isCompleted: Bool
    public var completionDate: Date?
    public var creationDate: Date?
    public var priority: TaskPriority
    public var recurrenceRule: RecurrenceRule?
    public var url: URL?

    public var recurrence: RecurrenceFrequency {
        get { recurrenceRule?.frequency ?? .none }
        set {
            if newValue == .none {
                recurrenceRule = nil
            } else if recurrenceRule?.frequency != newValue {
                recurrenceRule = RecurrenceRule(frequency: newValue)
            }
        }
    }

    public var isRecurring: Bool {
        recurrenceRule != nil
    }

    public var stableLinkID: String {
        externalID.isEmpty ? id : externalID
    }

    public var isSubtask: Bool {
        !(parentReminderID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    public init(
        id: String,
        externalID: String = "",
        parentReminderID: String? = nil,
        listID: String,
        title: String,
        notesBody: String = "",
        checklist: [ChecklistItem] = [],
        tags: [String] = [],
        dueDate: Date? = nil,
        hasDueTime: Bool = false,
        startDate: Date? = nil,
        deadlineDate: Date? = nil,
        isCompleted: Bool = false,
        completionDate: Date? = nil,
        creationDate: Date? = nil,
        priority: TaskPriority = .none,
        recurrence: RecurrenceFrequency = .none,
        recurrenceRule: RecurrenceRule? = nil,
        url: URL? = nil
    ) {
        self.id = id
        self.externalID = externalID
        let trimmedParent = parentReminderID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.parentReminderID = (trimmedParent?.isEmpty == false) ? trimmedParent : nil
        self.listID = listID
        self.title = title
        self.notesBody = notesBody
        self.checklist = checklist
        self.tags = tags
        self.dueDate = dueDate
        self.hasDueTime = hasDueTime
        self.startDate = startDate
        self.deadlineDate = deadlineDate
        self.isCompleted = isCompleted
        self.completionDate = completionDate
        self.creationDate = creationDate
        self.priority = priority
        self.recurrenceRule = recurrenceRule.flatMap { $0.isEffectivelyNone ? nil : $0 }
            ?? (recurrence == .none ? nil : RecurrenceRule(frequency: recurrence))
        self.url = url
    }

    public static let somedayTagNames: Set<String> = ["someday", "某天"]
    public static let eveningTagNames: Set<String> = ["evening", "今晚"]
    public static let anytimeTagNames: Set<String> = ["anytime", "随时"]
    public static let canceledTagNames: Set<String> = ["canceled", "已取消"]
    public static let pinTag = "tr-pinned"
    public var isPinned: Bool { tags.contains { $0.lowercased() == Self.pinTag } }

    public static let internalTagNames: Set<String> = somedayTagNames
        .union(eveningTagNames)
        .union(anytimeTagNames)
        .union(canceledTagNames)
        .union([pinTag])

    public var isSomeday: Bool {
        tags.contains { Self.somedayTagNames.contains($0.lowercased()) }
    }

    public var hasEveningTag: Bool {
        tags.contains { Self.eveningTagNames.contains($0.lowercased()) }
    }

    public var isAnytimeExplicit: Bool {
        tags.contains { Self.anytimeTagNames.contains($0.lowercased()) }
    }

    public var isCanceled: Bool {
        tags.contains { Self.canceledTagNames.contains($0.lowercased()) }
    }

    /// Use the start to show upcoming ranges, but only mark them late once they end.
    public func isAlertOverdue(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let end = effectiveScheduleDate else { return false }
        return calendar.compare(end, to: now, toGranularity: hasDueTime ? .minute : .day) == .orderedAscending
    }

    public var effectiveScheduleDate: Date? {
        dueDate ?? startDate
    }

    public func scheduleRange(calendar: Calendar = .current) -> (start: Date, end: Date)? {
        guard let startDate, let dueDate else { return nil }
        if hasDueTime {
            return dueDate > startDate ? (startDate, dueDate) : nil
        }
        let startDay = calendar.startOfDay(for: startDate)
        let endDay = calendar.startOfDay(for: dueDate)
        return endDay > startDay ? (startDay, endDay) : nil
    }

    public var hasNotesOrChecklist: Bool {
        !notesBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !checklist.isEmpty
    }

    public var checklistProgress: (completed: Int, total: Int) {
        let completed = checklist.filter(\.isCompleted).count
        return (completed, checklist.count)
    }

    public var encodedNotes: String? {
        NotesCodec.encode(
            body: notesBody,
            checklist: checklist,
            tags: tags,
            deadlineDate: deadlineDate,
            parentReminderID: parentReminderID
        )
    }

    /// Visible tags excluding internal system tags.
    public var displayTags: [String] {
        tags.filter { !Self.internalTagNames.contains($0.lowercased()) }
    }

    /// Inline tags and the separate tag line share the same storage in Reminders.
    /// Only drop tags that disappeared from the editor, keeping unrelated metadata.
    public mutating func editNotes(_ text: String, previousText: String? = nil) {
        let previous = previousText ?? notesBody
        notesBody = text
        guard previous.contains("#") || text.contains("#") else { return }
        let old = Set(NotesCodec.parse(previous).tags.map { $0.lowercased() })
        let current = NotesCodec.parse(text).tags
        let removed = old.subtracting(current.map { $0.lowercased() }).subtracting(Self.internalTagNames)
        tags = NotesCodec.normalizeTags(tags.filter { !removed.contains($0.lowercased()) } + current)
    }

    public mutating func removeTag(_ tag: String) {
        tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        notesBody = NotesCodec.removingTag(tag, fromBody: notesBody)
    }

    public func isOverdue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let schedule = effectiveScheduleDate else { return false }
        let startOfToday = calendar.startOfDay(for: now)
        return schedule < startOfToday
    }

    public func isDueToday(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let schedule = effectiveScheduleDate else { return false }
        return calendar.isDate(schedule, inSameDayAs: now)
    }

    public func isEvening(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted else { return false }
        guard isDueToday(now: now, calendar: calendar) else { return false }
        if hasEveningTag {
            return true
        }
        if hasDueTime, let schedule = effectiveScheduleDate {
            let hour = calendar.component(.hour, from: schedule)
            return hour >= 18
        }
        return false
    }

    public func isUpcoming(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let schedule = effectiveScheduleDate else { return false }
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return false
        }
        return schedule >= startOfTomorrow
    }

    public mutating func setSomeday(_ enabled: Bool) {
        if enabled {
            if !isSomeday {
                tags.append("someday")
            }
        } else {
            tags.removeAll { Self.somedayTagNames.contains($0.lowercased()) }
        }
    }

    public mutating func setEveningTag(_ enabled: Bool) {
        if enabled {
            if !hasEveningTag {
                tags.append("今晚")
            }
        } else {
            tags.removeAll { Self.eveningTagNames.contains($0.lowercased()) }
        }
    }

    public mutating func setAnytimeTag(_ enabled: Bool) {
        if enabled {
            if !isAnytimeExplicit {
                tags.append("anytime")
            }
        } else {
            tags.removeAll { Self.anytimeTagNames.contains($0.lowercased()) }
        }
    }

    public mutating func setCanceled(_ enabled: Bool) {
        if enabled {
            if !isCanceled {
                tags.append("canceled")
            }
        } else {
            tags.removeAll { Self.canceledTagNames.contains($0.lowercased()) }
        }
    }
}
