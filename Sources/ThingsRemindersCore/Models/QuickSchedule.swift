import Foundation

/// Each command changes only the requested part of the schedule.
public enum QuickSchedule: Equatable, Sendable {
    case day(Date)
    case time(hour: Int, minute: Int)
    case allDay
    case clear

    public func applying(to original: ReminderItem, now: Date = Date(), calendar: Calendar = .current) -> ReminderItem? {
        var item = original
        let existing = item.effectiveScheduleDate
        let day: Date
        let hour: Int?
        let minute: Int?
        switch self {
        case .day(let date):
            day = date
            hour = original.hasDueTime ? existing.map { calendar.component(.hour, from: $0) } : nil
            minute = original.hasDueTime ? existing.map { calendar.component(.minute, from: $0) } : nil
        case let .time(h, m):
            guard (0...23).contains(h), (0...59).contains(m) else { return nil }
            day = existing ?? now
            hour = h
            minute = m
        case .allDay:
            guard let existing else { return nil }
            day = existing
            hour = nil
            minute = nil
        case .clear:
            guard !item.isRecurring else { return nil }
            item.dueDate = nil
            item.hasDueTime = false
            item.startDate = nil
            item.setEveningTag(false)
            return item
        }
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        guard let date = calendar.date(from: components), calendar.date(date, matchesComponents: components) else { return nil }
        item.dueDate = date
        item.hasDueTime = hour != nil
        item.startDate = nil
        item.setSomeday(false)
        item.setEveningTag(false)
        item.setAnytimeTag(false)
        return item
    }
}
