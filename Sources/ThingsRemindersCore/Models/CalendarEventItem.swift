import Foundation

public struct SystemCalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let sourceTitle: String
    public let colorHex: String

    public init(id: String, title: String, sourceTitle: String = "", colorHex: String = "#5856D6") {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.colorHex = colorHex
    }
}

public struct CalendarEventItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let eventIdentifier: String
    public let calendarID: String
    public let calendarTitle: String
    public let calendarColorHex: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let location: String?
    public let notes: String?
    public let url: URL?

    private static let timeFormatterLock = NSLock()
    private static let cachedTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    public init(
        eventIdentifier: String,
        calendarID: String,
        calendarTitle: String,
        calendarColorHex: String = "#5856D6",
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        location: String? = nil,
        notes: String? = nil,
        url: URL? = nil
    ) {
        self.eventIdentifier = eventIdentifier
        self.id = "\(eventIdentifier)@\(Int(startDate.timeIntervalSince1970))"
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        let trimmedLocation = location?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.location = (trimmedLocation?.isEmpty == false) ? trimmedLocation : nil
        let trimmedNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = (trimmedNotes?.isEmpty == false) ? trimmedNotes : nil
        self.url = url
    }

    public func spans(day: Date, calendar: Calendar = .current) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }
        if isAllDay {
            let startDay = calendar.startOfDay(for: startDate)
            let endDay = calendar.startOfDay(for: endDate)
            return dayStart >= startDay && dayStart <= max(startDay, endDay)
        }
        if endDate <= startDate {
            return startDate >= dayStart && startDate < nextDay
        }
        return startDate < nextDay && endDate > dayStart
    }

    public func timeLabel(on day: Date, calendar: Calendar = .current) -> String {
        if isAllDay {
            return "全天"
        }
        let dayStart = calendar.startOfDay(for: day)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return Self.formatTime(startDate, timeZone: calendar.timeZone)
        }
        if startDate < dayStart && endDate >= nextDay {
            return "全天"
        }
        if startDate < dayStart {
            return "截至 \(Self.formatTime(endDate, timeZone: calendar.timeZone))"
        }
        if endDate > nextDay {
            return "\(Self.formatTime(startDate, timeZone: calendar.timeZone)) 起"
        }
        if endDate <= startDate {
            return Self.formatTime(startDate, timeZone: calendar.timeZone)
        }
        return "\(Self.formatTime(startDate, timeZone: calendar.timeZone)) – \(Self.formatTime(endDate, timeZone: calendar.timeZone))"
    }

    public func compactTimeLabel(on day: Date, calendar: Calendar = .current) -> String {
        if isAllDay {
            return ""
        }
        let dayStart = calendar.startOfDay(for: day)
        if startDate < dayStart {
            return "全天"
        }
        return Self.formatTime(startDate, timeZone: calendar.timeZone)
    }

    private static func formatTime(_ date: Date, timeZone: TimeZone) -> String {
        timeFormatterLock.lock()
        defer { timeFormatterLock.unlock() }
        cachedTimeFormatter.timeZone = timeZone
        return cachedTimeFormatter.string(from: date)
    }
}
