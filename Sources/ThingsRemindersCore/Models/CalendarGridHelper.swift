import Foundation

public enum CalendarGridHelper {
    public static func mondayFirstCalendar(basedOn base: Calendar = .current) -> Calendar {
        var calendar = base
        calendar.firstWeekday = 2 // Monday
        return calendar
    }

    public static func startOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let cal = mondayFirstCalendar(basedOn: calendar)
        let components = cal.dateComponents([.year, .month], from: date)
        guard let start = cal.date(from: components) else {
            return cal.startOfDay(for: date)
        }
        return cal.startOfDay(for: start)
    }

    /// Returns 35 (5 weeks) or 42 (6 weeks) consecutive start-of-day dates
    /// forming a Monday-first grid covering the month containing `date`.
    public static func monthGridDays(for date: Date, calendar: Calendar = .current) -> [Date] {
        let cal = mondayFirstCalendar(basedOn: calendar)
        let monthStart = startOfMonth(for: date, calendar: cal)
        guard let dayRange = cal.range(of: .day, in: .month, for: monthStart) else {
            return []
        }

        let weekday = cal.component(.weekday, from: monthStart) // Sunday = 1, Monday = 2, ..., Saturday = 7
        let leadingOffset = (weekday - 2 + 7) % 7
        let totalNeeded = leadingOffset + dayRange.count
        let totalCells = totalNeeded <= 35 ? 35 : 42

        guard let gridStart = cal.date(byAdding: .day, value: -leadingOffset, to: monthStart) else {
            return []
        }

        return (0..<totalCells).compactMap { offset in
            cal.date(byAdding: .day, value: offset, to: gridStart).map { cal.startOfDay(for: $0) }
        }
    }

    /// Returns 7 consecutive start-of-day dates from Monday through Sunday
    /// for the week containing `date`.
    public static func weekGridDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let cal = mondayFirstCalendar(basedOn: calendar)
        let dayStart = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: dayStart)
        let offsetFromMonday = (weekday - 2 + 7) % 7

        guard let monday = cal.date(byAdding: .day, value: -offsetFromMonday, to: dayStart) else {
            return []
        }

        return (0..<7).compactMap { offset in
            cal.date(byAdding: .day, value: offset, to: monday).map { cal.startOfDay(for: $0) }
        }
    }
}
