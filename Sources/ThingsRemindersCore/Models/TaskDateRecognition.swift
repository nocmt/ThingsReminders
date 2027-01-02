import Foundation

/// A single, unambiguous schedule in a new task title. Keep the original text
/// in the editor until submission so typing, IME composition and opt-out are lossless.
public struct TaskDateRecognition: Equatable, Sendable {
    public let title: String
    public var dueDate: Date
    public let hasTime: Bool
    public var startDate: Date?
    public var recurrenceRule: RecurrenceRule?
    public var advance: Int?
    public var deadlineOnly = false
    public var tags: [String] = []
    public var priority: TaskPriority?

    public var summary: String {
        var parts = [String]()
        if let rule = recurrenceRule { parts.append(rule.baseDisplayName) }
        if deadlineOnly { parts.append("截止") }
        if let startDate { parts.append(startDate.formatted(date: .omitted, time: .shortened) + " →") }
        parts.append(dueDate.formatted(date: .abbreviated, time: hasTime ? .shortened : .omitted))
        if let advance { parts.append("提前 \(advance) 分钟") }
        if let priority { parts.append(priority.displayName) }
        return (parts + tags.map { "#" + $0 }).joined(separator: " ")
    }

    private static let datePattern = try! NSRegularExpression(pattern:
        #"大后天|后天|明天|今天|明早|明晚|今晚|今早|(?:下下|下|本|这)?(?:星期|周|礼拜)[一二三四五六日天]|(?<![\d./-])(?:\d{4}年)?\d{1,2}月\d{1,2}[日号]?(?!\d)|(?<![\d./-])(?:\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}/\d{1,2})(?![\d/-])"#
    )
    private static let timePattern = try! NSRegularExpression(pattern:
        #"(?<![\d.:：])(?:(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|晚间)\s*)?([0-9]{1,2}|[一二两三四五六七八九十零]{1,3})(?:[:：]([0-9]{2})(?![:：\d])|[点时](?:(半|一刻|三刻)|([0-9]{1,2}|[一二两三四五六七八九十零]{1,3})分?)?钟?(?![\d个章节倍%钟]|小时))"#
    )
    private static let relativePattern = try! NSRegularExpression(pattern:
        #"(?<![\d.])([0-9]{1,4}|半|[一二两三四五六七八九十]{1,3})\s*(分钟|小时|天)后"#
    )

    public static func parse(
        _ text: String, now: Date = Date(), contextDay: Date? = nil, calendar: Calendar = .current
    ) -> Self? {
        guard !text.contains("://") else { return nil }
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var tags: [String] = []
        var priority: TaskPriority?
        let meta = try! NSRegularExpression(pattern: #"(?:^|\s)(#[\p{L}\d_-]+|[!！][高中低])(?=\s|$)"#)
        for match in meta.matches(in: input, range: NSRange(input.startIndex..., in: input)).reversed() {
            let token = (input as NSString).substring(with: match.range(at: 1))
            if token.first == "#" {
                tags.insert(String(token.dropFirst()), at: 0)
            } else {
                priority = token.last == "高" ? .high : (token.last == "中" ? .medium : .low)
            }
            input = (input as NSString).replacingCharacters(in: match.range, with: "")
        }
        var advance: Int?
        if let range = input.range(of: #"提前\d{1,4}(分钟|小时|天)提醒"#, options: .regularExpression) {
            let token = String(input[range])
            guard let count = Int(token.filter(\.isNumber)) else { return nil }
            let value = count * (token.contains("天") ? 1440 : token.contains("小时") ? 60 : 1)
            guard (1...10080).contains(value) else { return nil }
            advance = value
            input.removeSubrange(range)
        }
        var rule: RecurrenceRule?
        if let range = input.range(of: #"每个?(工作日|天|日|周[一二三四五六日天]|星期[一二三四五六日天]|月\d{1,2}[日号])"#, options: .regularExpression) {
            let token = String(input[range])
            var replacement = "今天"
            if token.contains("工作日") {
                rule = .weekdays
            } else if token.contains("周") || token.contains("星期") {
                replacement = "周" + String(token.suffix(1))
                rule = .weekly
            } else if token.contains("月") {
                guard let day = Int(token.filter(\.isNumber)), (1...31).contains(day),
                      let candidate = calendar.nextDate(after: calendar.startOfDay(for: now).addingTimeInterval(-1),
                        matching: DateComponents(day: day), matchingPolicy: .strict) else { return nil }
                replacement = "\(calendar.component(.year, from: candidate))年\(calendar.component(.month, from: candidate))月\(day)日"
                rule = .monthly
            } else {
                rule = .daily
            }
            input.replaceSubrange(range, with: replacement)
        }
        var endText: String?
        let clocks = timePattern.matches(in: input, range: NSRange(input.startIndex..., in: input))
        if clocks.count == 2 {
            let start = NSMaxRange(clocks[0].range)
            let gap = NSRange(location: start, length: clocks[1].range.location - start)
            let ns = input as NSString
            guard rule == nil, ["到","至","-","–","~","—"].contains(ns.substring(with: gap).trimmingCharacters(in: .whitespaces)) else { return nil }
            var end = ns.substring(with: clocks[1].range)
            if clocks[1].range(at: 1).location == NSNotFound, clocks[0].range(at: 1).location != NSNotFound,
               let h = number(ns.substring(with: clocks[1].range(at: 2))), h < 12 {
                end = ns.substring(with: clocks[0].range(at: 1)) + end
            }
            endText = end
            input = ns.replacingCharacters(in: NSUnionRange(gap, clocks[1].range), with: "")
        }
        var deadline = false
        if let date = datePattern.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
           (input as NSString).substring(from: NSMaxRange(date.range)).hasPrefix("之前") {
            input = (input as NSString).replacingCharacters(in: NSRange(location: NSMaxRange(date.range), length: 2), with: "")
            deadline = true
        }
        guard var result = simple(input, now: now, contextDay: contextDay, calendar: calendar),
              advance == nil || result.hasTime, !deadline || (rule == nil && !result.hasTime) else { return nil }
        if let endText {
            let day = calendar.startOfDay(for: result.dueDate)
            guard let end = simple(endText + " 结束", now: day, contextDay: day, calendar: calendar),
                  end.dueDate > result.dueDate else { return nil }
            result.startDate = result.dueDate
            result.dueDate = end.dueDate
        }
        if let rule {
            var candidate = result.dueDate
            if result.hasTime && candidate < now {
                let unit: Calendar.Component = rule.frequency == .monthly ? .month : rule == .weekly ? .weekOfYear : .day
                if unit == .month {
                    let fields = calendar.dateComponents([.day, .hour, .minute], from: candidate)
                    guard let next = calendar.nextDate(after: now, matching: fields, matchingPolicy: .strict) else { return nil }
                    candidate = next
                } else {
                    guard let next = calendar.date(byAdding: unit, value: 1, to: candidate) else { return nil }
                    candidate = next
                }
            }
            while rule == .weekdays && [1,7].contains(calendar.component(.weekday, from: candidate)) {
                guard let next = calendar.date(byAdding: .day, value: 1, to: candidate) else { return nil }
                candidate = next
            }
            result.dueDate = candidate
        }
        result.recurrenceRule = rule
        result.advance = advance
        result.deadlineOnly = deadline
        result.tags = tags
        result.priority = priority
        return result
    }

    private static func simple(_ text: String, now: Date, contextDay: Date?, calendar: Calendar) -> Self? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !input.contains("://"),
              input.range(of: #"每(?:个)?(?:天|日|周|月|年|星期|工作日|晚|早)"#, options: .regularExpression) == nil else { return nil }
        let source = input as NSString
        let all = NSRange(location: 0, length: source.length)
        let dates = datePattern.matches(in: input, range: all)
        let times = timePattern.matches(in: input, range: all)
        let offsets = relativePattern.matches(in: input, range: all)
        guard dates.count <= 1, times.count <= 1, offsets.count <= 1 else { return nil }

        func result(_ range: NSRange, _ date: Date, timed: Bool) -> Self? {
            let before = source.substring(to: range.location)
            let after = source.substring(from: NSMaxRange(range))
            let remainder = (before + after).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remainder.isEmpty, !before.hasSuffix("#"),
                  !after.hasPrefix("前后"), !after.hasPrefix("钟后"), !after.hasPrefix("后") else { return nil }
            let title = before.hasSuffix(" ") && after.hasPrefix(" ")
                ? before + after.drop(while: { $0 == " " }) : remainder
            return Self(title: title.trimmingCharacters(in: .whitespacesAndNewlines), dueDate: date, hasTime: timed)
        }

        if let offset = offsets.first {
            guard dates.isEmpty, times.isEmpty else { return nil }
            let amount = source.substring(with: offset.range(at: 1))
            let unit = source.substring(with: offset.range(at: 2))
            let isHalfHour = amount == "半" && unit == "小时"
            guard let count = isHalfHour ? 30 : number(amount), count > 0 else { return nil }
            let component: Calendar.Component = unit == "天" ? .day : (isHalfHour || unit == "分钟" ? .minute : .hour)
            guard let date = calendar.date(byAdding: component, value: count, to: now) else { return nil }
            let timed = component != .day
            let due = timed ? calendar.dateInterval(of: .minute, for: date)?.start : calendar.startOfDay(for: date)
            return due.flatMap { result(offset.range, $0, timed: timed) }
        }

        let token = dates.first.map { source.substring(with: $0.range) }
        let day: Date
        if let token {
            guard let parsed = parseDay(token, now: now, calendar: calendar) else { return nil }
            day = parsed
        } else {
            day = calendar.startOfDay(for: contextDay ?? now)
        }

        guard let time = times.first else {
            guard let date = dates.first else { return nil }
            // Do not partially consume an unfinished or malformed clock.
            let rest = source.substring(from: NSMaxRange(date.range))
            guard rest.range(of: #"^\s*(?:上午|中午|下午|晚上|凌晨|早上|\d+[:：])"#, options: .regularExpression) == nil else { return nil }
            if token == "今晚" || token == "明晚" || token == "今早" || token == "明早" {
                let hour = token?.last == "晚" ? 19 : 9
                return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
                    .flatMap { result(date.range, $0, timed: true) }
            }
            return result(date.range, day, timed: false)
        }

        var range = time.range
        if let date = dates.first {
            guard time.range.location >= NSMaxRange(date.range) else { return nil }
            let gap = NSRange(location: NSMaxRange(date.range), length: time.range.location - NSMaxRange(date.range))
            guard source.substring(with: gap).trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            range = NSUnionRange(date.range, time.range)
        }
        func group(_ i: Int) -> String {
            let part = time.range(at: i)
            return part.location == NSNotFound ? "" : source.substring(with: part)
        }
        var period = group(1)
        if token?.last == "晚" { period = "晚上" }
        if token?.last == "早" { period = "早上" }
        guard var hour = number(group(2)), hour < 24 else { return nil }
        // Bare Chinese numerals in prose like “买一点水果” are too ambiguous.
        if token == nil && period.isEmpty && Int(group(2)) == nil && time.range.location != 0 { return nil }
        switch period {
        case "下午", "傍晚", "晚上", "晚间":
            if hour < 12 { hour += 12 }
        case "中午":
            if (1...5).contains(hour) { hour += 12 }
        case "凌晨", "早上", "早晨", "上午":
            guard hour <= 12 else { return nil }
            if hour == 12 && period == "凌晨" { hour = 0 }
        default: break
        }
        let digits = group(3) + group(5)
        let fraction = ["半": 30, "一刻": 15, "三刻": 45][group(4)]
        guard let minute = digits.isEmpty ? (fraction ?? 0) : number(digits), minute < 60 else { return nil }
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        guard var due = calendar.date(from: components), calendar.date(due, matchesComponents: components) else { return nil }
        if token == nil && due < now && calendar.isDate(day, inSameDayAs: now) {
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: due) else { return nil }
            due = tomorrow
        }
        return result(range, due, timed: true)
    }

    private static func number(_ text: String) -> Int? {
        if let value = Int(text) { return value }
        if text == "两" { return 2 }
        if text.count == 1 { return text.first?.wholeNumberValue }
        if text.hasPrefix("零"), text.count == 2 { return text.last?.wholeNumberValue }
        guard let ten = text.firstIndex(of: "十") else { return nil }
        let tens = text[..<ten]
        let ones = text[text.index(after: ten)...]
        guard tens.count <= 1, ones.count <= 1 else { return nil }
        return (tens.first?.wholeNumberValue ?? 1) * 10 + (ones.first?.wholeNumberValue ?? 0)
    }

    private static func parseDay(_ token: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let relative = ["今天": 0, "今晚": 0, "今早": 0, "明天": 1, "明晚": 1, "明早": 1, "后天": 2, "大后天": 3]
        if let offset = relative[token] {
            return calendar.date(byAdding: .day, value: offset, to: today)
        }
        let weekdays: [Character: Int] = ["一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6, "天": 6]
        if token.first?.isNumber == false, let weekday = token.last, let target = weekdays[weekday] {
            let current = (calendar.component(.weekday, from: now) + 5) % 7
            let delta = target - current
            let weeks: Int
            switch token.first {
            case "下": weeks = token.hasPrefix("下下") ? 2 : 1
            case "本", "这": weeks = 0
            default: weeks = delta < 0 ? 1 : 0
            }
            return calendar.date(byAdding: .day, value: delta + 7 * weeks, to: today)
        }
        let parts = token.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let year = parts.count == 3 ? parts[0] : calendar.component(.year, from: today)
        var components = DateComponents(year: year, month: parts[parts.count - 2], day: parts.last)
        func exactDay() -> Date? {
            guard let date = calendar.date(from: components), calendar.date(date, matchesComponents: components) else { return nil }
            return date
        }
        if parts.count == 2, let date = exactDay(), date < today { components.year = year + 1 }
        return exactDay()
    }

    public func applying(to item: ReminderItem) -> ReminderItem {
        var updated = item
        updated.title = title
        updated.dueDate = deadlineOnly ? nil : dueDate
        if deadlineOnly { updated.deadlineDate = dueDate }
        if let recurrenceRule { updated.recurrenceRule = recurrenceRule }
        if let advance { updated.alertMinutes = [advance] }
        updated.tags = NotesCodec.normalizeTags(updated.tags + tags)
        updated.priority = priority ?? updated.priority
        updated.hasDueTime = hasTime
        updated.startDate = startDate
        updated.setSomeday(false)
        updated.setAnytimeTag(false)
        updated.setEveningTag(false)
        return updated
    }
}

extension ReminderDraft {
    mutating func recognizeSchedule(now: Date = Date(), calendar: Calendar = .current) {
        guard let parsed = TaskDateRecognition.parse(title, now: now, contextDay: dueDate, calendar: calendar) else { return }
        applyRecognition(parsed)
    }

    public mutating func applyRecognition(_ parsed: TaskDateRecognition) {
        title = parsed.title
        dueDate = parsed.deadlineOnly ? nil : parsed.dueDate
        if parsed.deadlineOnly { deadlineDate = parsed.dueDate }
        startDate = parsed.startDate
        if let rule = parsed.recurrenceRule { recurrenceRule = rule }
        if let advance = parsed.advance { alertMinutes = [advance] }
        tags = NotesCodec.normalizeTags(tags + parsed.tags)
        priority = parsed.priority ?? priority
        hasDueTime = parsed.hasTime
        tags.removeAll { ReminderItem.somedayTagNames.contains($0.lowercased()) || ReminderItem.anytimeTagNames.contains($0.lowercased()) }
    }
}
