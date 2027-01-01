import Foundation

public enum CalendarPromptCategory: String, CaseIterable, Hashable, Sendable, Identifiable {
    case holiday
    case anniversary
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .holiday: return "节假日"
        case .anniversary: return "纪念日"
        case .other: return "其他日历"
        }
    }

    public static func classify(_ event: CalendarEventItem) -> Self {
        let text = "\(event.calendarTitle) \(event.title)".lowercased()
        let anniversaryTerms = [
            "纪念日", "生日", "anniversary", "birthday"
        ]
        if anniversaryTerms.contains(where: text.contains) {
            return .anniversary
        }
        let holidayTerms = [
            "节假日", "节日", "法定假", "holiday"
        ]
        if holidayTerms.contains(where: text.contains) {
            return .holiday
        }
        return .other
    }
}

public extension CalendarEventItem {
    var promptCategory: CalendarPromptCategory {
        CalendarPromptCategory.classify(self)
    }
}
