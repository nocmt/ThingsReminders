import Foundation

extension ReminderItem {
    public func advancingOccurrence(calendar: Calendar = .current) -> ReminderItem? {
        guard !isCompleted, var rule = recurrenceRule, let date = dueDate else { return nil }
        var next: Date?
        switch rule.frequency {
        case .none: return nil
        case .daily: next = calendar.date(byAdding: .day, value: rule.interval, to: date)
        case .weekly:
            let today = (calendar.component(.weekday, from: date) + 5) % 7
            let weekdays = rule.weekdays.map { ($0.rawValue + 5) % 7 }.sorted()
            let offset = weekdays.first(where: { $0 > today }) ?? ((weekdays.first ?? today) + 7 * rule.interval)
            next = calendar.date(byAdding: .day, value: offset - today, to: date)
        case .monthly, .yearly:
            let unit: Calendar.Component = rule.frequency == .monthly ? .month : .year
            for step in 1...12 {
                guard let candidate = calendar.date(byAdding: unit, value: step * rule.interval, to: date) else { break }
                if calendar.component(.day, from: candidate) == calendar.component(.day, from: date) {
                    next = candidate
                    break
                }
            }
        }
        guard let next, next > date else { return nil }
        switch rule.end {
        case .never: break
        case .afterCount(let count):
            guard count > 1 else { return nil }
            rule.end = .afterCount(count - 1)
        case .onDate(let end):
            guard calendar.startOfDay(for: next) <= calendar.startOfDay(for: end) else { return nil }
        }
        var result = self
        result.dueDate = next
        result.startDate = next
        result.recurrenceRule = rule
        return result
    }
}
