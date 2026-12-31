import AppKit
import SwiftUI
import ThingsRemindersCore

enum ThingsTheme {
    /// Adaptive accent blue informed by Things 3 Asset Catalog observation:
    /// Light sRGB (0.314, 0.612, 1.0) / Dark sRGB (0.361, 0.647, 1.0).
    static let accentBlue = adaptiveColor(
        light: NSColor(srgbRed: 0.314, green: 0.612, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 0.361, green: 0.647, blue: 1.0, alpha: 1.0)
    )

    static let canvasBackground = adaptiveColor(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 0.118, green: 0.122, blue: 0.133, alpha: 1.0)
    )

    static let sidebarBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.961, green: 0.965, blue: 0.973, alpha: 1.0),
        dark: NSColor(srgbRed: 0.145, green: 0.149, blue: 0.165, alpha: 1.0)
    )

    static let cardBackground = adaptiveColor(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 0.165, green: 0.173, blue: 0.188, alpha: 1.0)
    )

    static let cardBorder = adaptiveColor(
        light: NSColor(srgbRed: 0.890, green: 0.902, blue: 0.925, alpha: 1.0),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.10)
    )

    static let toolbarBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.980, green: 0.982, blue: 0.988, alpha: 0.95),
        dark: NSColor(srgbRed: 0.137, green: 0.141, blue: 0.157, alpha: 0.95)
    )

    static let selectedRowBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.863, green: 0.922, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 0.161, green: 0.239, blue: 0.341, alpha: 1.0)
    )

    static let sidebarSelectedBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.882, green: 0.902, blue: 0.937, alpha: 1.0),
        dark: NSColor(srgbRed: 0.215, green: 0.231, blue: 0.267, alpha: 1.0)
    )

    static let hoverRowBackground = adaptiveColor(
        light: NSColor(srgbRed: 0.955, green: 0.962, blue: 0.976, alpha: 1.0),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.05)
    )

    static let hairline = adaptiveColor(
        light: NSColor(srgbRed: 0.890, green: 0.902, blue: 0.925, alpha: 0.8),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    )

    static let eveningTint = Color(hex: "#5E6AD2")
    static let overdueRed = Color(hex: "#E5484D")
    static let todayYellow = Color(hex: "#F5B700")
    static let logbookGreen = Color(hex: "#34A853")
    static let somedaySand = Color(hex: "#B59E6B")

    static let listPalette: [String] = [
        "#509CFF", "#34A853", "#F5B700", "#FF8C32",
        "#EB4D3D", "#E65AA0", "#8E63CE", "#2BA89E",
        "#6D7C90", "#B59E6B"
    ]

    private static func adaptiveColor(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

private enum HexColorCache {
    static let lock = NSLock()
    static var storage: [String: Color] = [:]
}

extension Color {
    init(hex: String) {
        guard let parsed = Self.parseHexKeyAndComponents(hex) else {
            self = ThingsTheme.accentBlue
            return
        }

        HexColorCache.lock.lock()
        if let cached = HexColorCache.storage[parsed.key] {
            HexColorCache.lock.unlock()
            self = cached
            return
        }
        let color = Color(.sRGB, red: parsed.r, green: parsed.g, blue: parsed.b, opacity: 1.0)
        HexColorCache.storage[parsed.key] = color
        HexColorCache.lock.unlock()
        self = color
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0B || byte == 0x0C || byte == 0x0D
    }

    private static func parseHexKeyAndComponents(_ raw: String) -> (key: String, r: Double, g: Double, b: Double)? {
        let source: String
        if raw.utf8.contains(where: { $0 >= 0x80 }) {
            source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            source = raw
        }

        let utf8 = source.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end && isASCIIWhitespace(utf8[start]) {
            start = utf8.index(after: start)
        }
        while end > start {
            let prev = utf8.index(before: end)
            if isASCIIWhitespace(utf8[prev]) {
                end = prev
            } else {
                break
            }
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        var value: UInt32 = 0
        var index = start
        while index < end {
            let byte = utf8[index]
            index = utf8.index(after: index)
            if byte == 0x23 { // '#'
                continue
            }
            guard bytes.count < 6 else { return nil }
            switch byte {
            case 0x30...0x39:
                value = (value << 4) | UInt32(byte - 0x30)
                bytes.append(byte)
            case 0x41...0x46:
                value = (value << 4) | UInt32(byte - 0x41 + 10)
                bytes.append(byte)
            case 0x61...0x66:
                value = (value << 4) | UInt32(byte - 0x61 + 10)
                bytes.append(byte - 0x20)
            default:
                return nil
            }
        }

        guard bytes.count == 6 else { return nil }
        let key = String(decoding: bytes, as: UTF8.self)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (key, r, g, b)
    }
}

enum TaskDateFormatter {
    struct DateContext {
        let now: Date
        let calendar: Calendar
        let startOfToday: Date
        let startOfTomorrow: Date
        let currentYear: Int

        init(now: Date = Date(), calendar: Calendar = .current) {
            self.now = now
            self.calendar = calendar
            let today = calendar.startOfDay(for: now)
            self.startOfToday = today
            self.startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
            self.currentYear = calendar.component(.year, from: now)
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/M/d"
        return f
    }()

    static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f
    }()

    static func badgeText(for item: ReminderItem, now: Date = Date(), calendar: Calendar = .current) -> (text: String, isOverdue: Bool, isEvening: Bool)? {
        badgeText(for: item, context: DateContext(now: now, calendar: calendar))
    }

    static func badgeText(for item: ReminderItem, context: DateContext) -> (text: String, isOverdue: Bool, isEvening: Bool)? {
        if let range = item.scheduleRange(calendar: context.calendar) {
            let overdue = !item.isCompleted && context.calendar.startOfDay(for: range.end) < context.startOfToday
            let isEvening = !item.isCompleted
                && item.hasDueTime
                && context.calendar.isDate(range.end, inSameDayAs: context.now)
                && context.calendar.component(.hour, from: range.end) >= 18
            return (rangeText(for: item, range: range, calendar: context.calendar, now: context.now), overdue, isEvening)
        }

        guard let due = item.dueDate else {
            if item.isSomeday {
                return ("某天", false, false)
            }
            return nil
        }

        if item.isCompleted {
            return (monthDayFormatter.string(from: due), false, false)
        }

        let calendar = context.calendar
        let startOfToday = context.startOfToday

        if due < startOfToday {
            let startDue = calendar.startOfDay(for: due)
            let days = calendar.dateComponents([.day], from: startDue, to: startOfToday).day ?? 1
            return (days <= 1 ? "昨天" : "逾期 \(days)天", true, false)
        }

        let startOfTomorrow = context.startOfTomorrow
        if due < startOfTomorrow {
            if item.hasDueTime {
                let isEve = item.hasEveningTag || calendar.component(.hour, from: due) >= 18
                return (timeFormatter.string(from: due), false, isEve)
            }
            if item.hasEveningTag {
                return ("今晚", false, true)
            }
            return ("今天", false, false)
        }

        if let dayAfterTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfTomorrow),
           due < dayAfterTomorrow {
            if item.hasDueTime {
                return ("明天 \(timeFormatter.string(from: due))", false, false)
            }
            return ("明天", false, false)
        }

        let sameYear = calendar.component(.year, from: due) == context.currentYear
        let formatter = sameYear ? monthDayFormatter : fullDateFormatter
        return (formatter.string(from: due), false, false)
    }

    static func scheduleText(for item: ReminderItem, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if let range = item.scheduleRange(calendar: calendar) {
            return rangeText(for: item, range: range, calendar: calendar, now: now)
        }
        guard let date = item.effectiveScheduleDate else { return nil }
        if item.hasDueTime {
            return "\(dayText(date, now: now, calendar: calendar)) \(timeFormatter.string(from: date))"
        }
        return dayText(date, now: now, calendar: calendar)
    }

    private static func rangeText(for item: ReminderItem, range: (start: Date, end: Date), calendar: Calendar,
                                  now: Date) -> String {
        if item.hasDueTime {
            if calendar.isDate(range.start, inSameDayAs: range.end) {
                return "\(dayText(range.start, now: now, calendar: calendar)) \(timeFormatter.string(from: range.start))–\(timeFormatter.string(from: range.end))"
            }
            return "\(shortDateFormatter.string(from: range.start)) \(timeFormatter.string(from: range.start))–\(shortDateFormatter.string(from: range.end)) \(timeFormatter.string(from: range.end))"
        }
        if calendar.component(.year, from: range.start) == calendar.component(.year, from: range.end) {
            return "\(monthDayFormatter.string(from: range.start))–\(monthDayFormatter.string(from: range.end))"
        }
        return "\(fullDateFormatter.string(from: range.start))–\(fullDateFormatter.string(from: range.end))"
    }

    private static func dayText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return "明天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "昨天" }
        return monthDayFormatter.string(from: date)
    }

    static func deadlineBadgeText(
        for deadline: Date?,
        isCompleted: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (text: String, isOverdue: Bool)? {
        deadlineBadgeText(for: deadline, isCompleted: isCompleted, context: DateContext(now: now, calendar: calendar))
    }

    static func deadlineBadgeText(
        for deadline: Date?,
        isCompleted: Bool,
        context: DateContext
    ) -> (text: String, isOverdue: Bool)? {
        guard let deadline else { return nil }

        let calendar = context.calendar
        let sameYear = calendar.component(.year, from: deadline) == context.currentYear
        let formattedDate = (sameYear ? monthDayFormatter : fullDateFormatter).string(from: deadline)

        if isCompleted {
            return ("截止 \(formattedDate)", false)
        }

        let startDeadline = calendar.startOfDay(for: deadline)
        let dayDiff = calendar.dateComponents([.day], from: context.startOfToday, to: startDeadline).day ?? 0

        if dayDiff < 0 {
            return ("截止 逾期 \(abs(dayDiff))天", true)
        }

        if dayDiff == 0 {
            return ("截止 今天", false)
        }

        if dayDiff == 1 {
            return ("截止 明天", false)
        }

        return ("截止 \(formattedDate)", false)
    }
}
