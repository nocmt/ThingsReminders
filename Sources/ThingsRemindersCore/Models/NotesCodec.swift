import Foundation

public struct ParsedNotes: Equatable, Sendable {
    public var body: String
    public var checklist: [ChecklistItem]
    public var tags: [String]
    public var deadlineDate: Date?
    public var parentReminderID: String?

    public init(
        body: String = "",
        checklist: [ChecklistItem] = [],
        tags: [String] = [],
        deadlineDate: Date? = nil,
        parentReminderID: String? = nil
    ) {
        self.body = body
        self.checklist = checklist
        self.tags = tags
        self.deadlineDate = deadlineDate
        self.parentReminderID = parentReminderID
    }
}

/// Lossless codec that stores Things-style checklists (`- [ ]` / `- [x]`),
/// `[deadline:YYYY-MM-DD]`, and `#tag` metadata directly inside `EKReminder.notes`
/// so reminders remain human-readable and sync natively via iCloud.
public enum NotesCodec {
    private static let checklistRegex = try! NSRegularExpression(
        pattern: #"^\s*[-*]\s*\[([ xX])\]\s*(.*)$"#,
        options: []
    )

    private static let tagRegex = try! NSRegularExpression(
        pattern: #"(?:^|(?<=\s))#([\p{L}\p{N}_-]+)"#,
        options: []
    )

    private static let hexColorRegex = try! NSRegularExpression(
        pattern: #"^(?=[0-9a-fA-F]{6}$|[0-9a-fA-F]{8}$)(?=.*[a-fA-F])[0-9a-fA-F]+$"#,
        options: []
    )

    private static let deadlineRegex = try! NSRegularExpression(
        pattern: #"^\s*\[deadline:(\d{4}-\d{2}-\d{2})\]\s*$"#,
        options: []
    )

    private static let parentRegex = try! NSRegularExpression(
        pattern: #"^\s*\[parent:([^\s\]]+)\]\s*$"#,
        options: []
    )

    private static let legacyProjectSelfRegex = try! NSRegularExpression(
        pattern: #"^\s*\[project:([^\]]+)\]\s*$"#,
        options: []
    )

    private static let legacyProjectHeadingsRegex = try! NSRegularExpression(
        pattern: #"^\s*\[headings:([^\]]+)\]\s*$"#,
        options: []
    )

    private static let legacyParentProjectRegex = try! NSRegularExpression(
        pattern: #"^\s*\[in:([^\]]+)\]\s*$"#,
        options: []
    )

    private static let legacyHeadingNameRegex = try! NSRegularExpression(
        pattern: #"^\s*\[heading:([^\]]+)\]\s*$"#,
        options: []
    )

    private static let deadlineFormatterLock = NSLock()
    private static let cachedDeadlineFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()

    public static func formatDeadlineDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        deadlineFormatterLock.lock()
        defer { deadlineFormatterLock.unlock() }
        cachedDeadlineFormatter.timeZone = timeZone
        return cachedDeadlineFormatter.string(from: date)
    }

    public static func parseDeadlineDate(_ string: String, timeZone: TimeZone = .current) -> Date? {
        deadlineFormatterLock.lock()
        defer { deadlineFormatterLock.unlock() }
        cachedDeadlineFormatter.timeZone = timeZone
        return cachedDeadlineFormatter.date(from: string)
    }

    public static func parse(_ rawNotes: String?) -> ParsedNotes {
        guard let rawNotes, !rawNotes.isEmpty else {
            return ParsedNotes()
        }

        let normalized: String
        if rawNotes.utf8.contains(UInt8(ascii: "\r")) {
            normalized = rawNotes.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        } else {
            normalized = rawNotes
        }

        // Fast path: plain prose with no metadata markers (`[`) or tags (`#`).
        let normalizedUTF8 = normalized.utf8
        if !normalizedUTF8.contains(UInt8(ascii: "[")) && !normalizedUTF8.contains(UInt8(ascii: "#")) {
            var lines = normalized.components(separatedBy: "\n")[...]
            while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.removeFirst()
            }
            while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.removeLast()
            }
            return ParsedNotes(body: lines.isEmpty ? "" : lines.joined(separator: "\n"))
        }

        let lines = normalized.components(separatedBy: "\n")

        var bodyLines: [String] = []
        var checklist: [ChecklistItem] = []
        var tags: [String] = []
        var seenTagsLowercased: Set<String> = []
        var deadlineDate: Date?
        var parentReminderID: String?

        func appendTag(_ rawTag: String) {
            let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !isLikelyHexColor(trimmed) else { return }
            let key = trimmed.lowercased()
            if seenTagsLowercased.insert(key).inserted {
                tags.append(trimmed)
            }
        }

        for line in lines {
            let utf8 = line.utf8
            let hasOpenBracket = utf8.contains(UInt8(ascii: "["))
            let hasHash = utf8.contains(UInt8(ascii: "#"))

            if !hasOpenBracket && !hasHash {
                bodyLines.append(line)
                continue
            }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if hasOpenBracket && utf8.contains(UInt8(ascii: "]")) {
                if utf8.contains(UInt8(ascii: ":")) {
                    // Silently strip legacy metadata markers written by earlier builds.
                    if legacyProjectSelfRegex.firstMatch(in: line, options: [], range: fullRange) != nil
                        || legacyProjectHeadingsRegex.firstMatch(in: line, options: [], range: fullRange) != nil
                        || legacyParentProjectRegex.firstMatch(in: line, options: [], range: fullRange) != nil
                        || legacyHeadingNameRegex.firstMatch(in: line, options: [], range: fullRange) != nil {
                        continue
                    }

                    if let deadlineMatch = deadlineRegex.firstMatch(in: line, options: [], range: fullRange) {
                        let rawDate = nsLine.substring(with: deadlineMatch.range(at: 1))
                        if deadlineDate == nil, let parsed = parseDeadlineDate(rawDate) {
                            deadlineDate = parsed
                        }
                        continue
                    }

                    if let parentMatch = parentRegex.firstMatch(in: line, options: [], range: fullRange) {
                        let rawParent = nsLine.substring(with: parentMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if parentReminderID == nil, !rawParent.isEmpty {
                            parentReminderID = rawParent
                        }
                        continue
                    }
                }

                if let match = checklistRegex.firstMatch(in: line, options: [], range: fullRange) {
                    let marker = nsLine.substring(with: match.range(at: 1))
                    let itemTitle = nsLine.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    checklist.append(
                        ChecklistItem(
                            title: itemTitle,
                            isCompleted: marker.lowercased() == "x"
                        )
                    )
                    continue
                }
            }

            if hasHash {
                let tagMatches = tagRegex.matches(in: line, options: [], range: fullRange)
                if !tagMatches.isEmpty {
                    let extractedLineTags = tagMatches.map { nsLine.substring(with: $0.range(at: 1)) }
                    let validLineTags = extractedLineTags.filter { !isLikelyHexColor($0) }

                    if !validLineTags.isEmpty && isTagOnlyLine(line, matches: tagMatches) {
                        for tag in validLineTags {
                            appendTag(tag)
                        }
                        continue
                    } else {
                        for tag in validLineTags {
                            appendTag(tag)
                        }
                    }
                }
            }

            bodyLines.append(line)
        }

        // Trim leading and trailing blank lines from body.
        while let first = bodyLines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
            bodyLines.removeFirst()
        }
        while let last = bodyLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            bodyLines.removeLast()
        }

        let body = bodyLines.joined(separator: "\n")
        return ParsedNotes(
            body: body,
            checklist: checklist,
            tags: tags,
            deadlineDate: deadlineDate,
            parentReminderID: parentReminderID
        )
    }

    public static func encode(
        body: String,
        checklist: [ChecklistItem],
        tags: [String],
        deadlineDate: Date? = nil,
        parentReminderID: String? = nil
    ) -> String? {
        var sections: [String] = []

        let trimmedBody = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            sections.append(trimmedBody)
        }

        let nonEmptyChecklist = checklist.filter {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !nonEmptyChecklist.isEmpty {
            let checklistBlock = nonEmptyChecklist
                .map { item in
                    let mark = item.isCompleted ? "x" : " "
                    let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    return "- [\(mark)] \(title)"
                }
                .joined(separator: "\n")
            sections.append(checklistBlock)
        }

        if let deadlineDate {
            sections.append("[deadline:\(formatDeadlineDate(deadlineDate))]")
        }

        if let parentReminderID {
            let cleanParent = parentReminderID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanParent.isEmpty {
                sections.append("[parent:\(cleanParent)]")
            }
        }

        let inlineTagsLowercased = extractInlineTagsLowercased(from: trimmedBody)
        let cleanTags = normalizeTags(tags).filter { !inlineTagsLowercased.contains($0.lowercased()) }
        if !cleanTags.isEmpty {
            let tagsLine = cleanTags.map { "#\($0)" }.joined(separator: " ")
            sections.append(tagsLine)
        }

        guard !sections.isEmpty else { return nil }
        return sections.joined(separator: "\n\n")
    }

    public static func normalizeTags(_ rawTags: [String]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for raw in rawTags {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                .replacingOccurrences(of: " ", with: "-")
            guard !cleaned.isEmpty else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                result.append(cleaned)
            }
        }
        return result
    }

    public static func removingTag(_ tag: String, fromBody body: String) -> String {
        let target = normalizeTags([tag]).first ?? tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !body.isEmpty, body.utf8.contains(UInt8(ascii: "#")) else { return body }
        let targetLower = target.lowercased()

        let normalized = body.utf8.contains(UInt8(ascii: "\r"))
            ? body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            : body
        let lines = normalized.components(separatedBy: "\n")

        var resultLines: [String] = []
        var removedAnyLine = false

        for line in lines {
            guard line.utf8.contains(UInt8(ascii: "#")) else {
                resultLines.append(line)
                continue
            }
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = tagRegex.matches(in: line, options: [], range: fullRange)
            let matchedToRemove = matches.filter { match in
                let token = nsLine.substring(with: match.range(at: 1))
                return !isLikelyHexColor(token) && token.lowercased() == targetLower
            }

            guard !matchedToRemove.isEmpty else {
                resultLines.append(line)
                continue
            }

            let mutable = NSMutableString(string: line)
            for match in matchedToRemove.reversed() {
                mutable.deleteCharacters(in: match.range)
            }
            let updatedRaw = mutable as String
            if updatedRaw.trimmingCharacters(in: .whitespaces).isEmpty {
                removedAnyLine = true
                continue
            }

            // Clean up leftover double spaces in content without touching leading indentation.
            let leadingPrefix = String(updatedRaw.prefix(while: { $0 == " " || $0 == "\t" }))
            var content = String(updatedRaw.dropFirst(leadingPrefix.count))
            while content.contains("  ") {
                content = content.replacingOccurrences(of: "  ", with: " ")
            }
            content = content.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
            resultLines.append(leadingPrefix + content)
        }

        if removedAnyLine {
            while let first = resultLines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
                resultLines.removeFirst()
            }
            while let last = resultLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                resultLines.removeLast()
            }
            var collapsed: [String] = []
            var previousWasBlank = false
            for line in resultLines {
                let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty
                if isBlank && previousWasBlank {
                    continue
                }
                collapsed.append(line)
                previousWasBlank = isBlank
            }
            resultLines = collapsed
        }

        return resultLines.joined(separator: "\n")
    }

    public static func renamingTag(_ oldTag: String, to newTag: String, inBody body: String) -> String {
        let target = normalizeTags([oldTag]).first ?? oldTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let replacement = normalizeTags([newTag]).first,
              !target.isEmpty,
              !body.isEmpty,
              body.utf8.contains(UInt8(ascii: "#")) else {
            return body
        }
        let targetLower = target.lowercased()

        let normalized = body.utf8.contains(UInt8(ascii: "\r"))
            ? body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            : body
        let lines = normalized.components(separatedBy: "\n")

        let resultLines = lines.map { line -> String in
            guard line.utf8.contains(UInt8(ascii: "#")) else { return line }
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = tagRegex.matches(in: line, options: [], range: fullRange)
            let matchedToRename = matches.filter { match in
                let token = nsLine.substring(with: match.range(at: 1))
                return !isLikelyHexColor(token) && token.lowercased() == targetLower
            }
            guard !matchedToRename.isEmpty else { return line }

            let mutable = NSMutableString(string: line)
            for match in matchedToRename.reversed() {
                mutable.replaceCharacters(in: match.range(at: 1), with: replacement)
            }
            return mutable as String
        }

        return resultLines.joined(separator: "\n")
    }

    private static func extractInlineTagsLowercased(from body: String) -> Set<String> {
        guard !body.isEmpty, body.utf8.contains(UInt8(ascii: "#")) else { return [] }
        var seen: Set<String> = []
        for line in body.components(separatedBy: "\n") {
            guard line.utf8.contains(UInt8(ascii: "#")) else { continue }
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = tagRegex.matches(in: line, options: [], range: fullRange)
            for match in matches {
                let token = nsLine.substring(with: match.range(at: 1))
                if !isLikelyHexColor(token) {
                    seen.insert(token.lowercased())
                }
            }
        }
        return seen
    }

    private static func isLikelyHexColor(_ token: String) -> Bool {
        let range = NSRange(location: 0, length: (token as NSString).length)
        return hexColorRegex.firstMatch(in: token, options: [], range: range) != nil
    }

    private static func isTagOnlyLine(_ line: String, matches: [NSTextCheckingResult]) -> Bool {
        let mutable = NSMutableString(string: line)
        for match in matches.reversed() {
            let range = match.range
            guard range.location != NSNotFound,
                  range.location + range.length <= mutable.length else {
                return false
            }
            mutable.deleteCharacters(in: range)
        }
        return (mutable as String).trimmingCharacters(in: .whitespaces).isEmpty
    }
}
