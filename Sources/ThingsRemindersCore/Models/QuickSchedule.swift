import Foundation

/// Each command changes only the requested part of the schedule.
public enum QuickSchedule: Equatable, Sendable {
    case day(Date)
    case time(hour: Int, minute: Int)
    case allDay
    case range(start: Date, end: Date, isAllDay: Bool)
    indirect case alerts(QuickSchedule, [Int])
    case clear

    public func applying(to original: ReminderItem, now: Date = Date(), calendar: Calendar = .current) -> ReminderItem? {
        var item = original
        let existing = item.effectiveScheduleDate
        let day: Date
        let hour: Int?
        let minute: Int?
        switch self {
        case let .alerts(schedule, values):
            guard var result = schedule.applying(to: original, now: now, calendar: calendar) else { return nil }
            result.alertMinutes = result.hasDueTime ? values : nil
            return result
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
        case let .range(start, end, isAllDay):
            guard !item.isRecurring else { return nil }
            let rangeStart: Date
            let rangeEnd: Date
            if isAllDay {
                rangeStart = calendar.startOfDay(for: start)
                rangeEnd = calendar.startOfDay(for: end)
                guard rangeEnd >= rangeStart else { return nil }
            } else {
                guard let startMinute = Self.minutePrecisionDate(start, calendar: calendar),
                      let endMinute = Self.minutePrecisionDate(end, calendar: calendar),
                      endMinute > startMinute else { return nil }
                rangeStart = startMinute
                rangeEnd = endMinute
            }
            item.startDate = isAllDay && rangeStart == rangeEnd ? nil : rangeStart
            item.dueDate = rangeEnd
            item.hasDueTime = !isAllDay
            item.setSomeday(false)
            item.setEveningTag(false)
            item.setAnytimeTag(false)
            return item
        case .clear:
            guard !item.isRecurring else { return nil }
            item.dueDate = nil
            item.hasDueTime = false
            item.alertMinutes = nil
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
        if hour == nil { item.alertMinutes = nil }
        item.startDate = nil
        item.setSomeday(false)
        item.setEveningTag(false)
        item.setAnytimeTag(false)
        return item
    }

    private static func minutePrecisionDate(_ date: Date, calendar: Calendar) -> Date? {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: components)
    }
}
