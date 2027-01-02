import Foundation

public struct DetectedNoteLink: Equatable, Hashable, Sendable {
    public let range: NSRange
    public let url: URL
    public let displayText: String

    public init(range: NSRange, url: URL, displayText: String) {
        self.range = range
        self.url = url
        self.displayText = displayText
    }
}

public enum NotesLinkDetector {
    private static let markdownLinkRegex = try! NSRegularExpression(
        pattern: #"\[([^\]\n]+)\]\(((?:https?://|thingsreminders://task/|mailto:)[^\s\)\n]+)\)"#,
        options: [.caseInsensitive]
    )

    private static let detectorLock = NSLock()
    private static let dataDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    private static let trailingTrimScalars: Set<Unicode.Scalar> = Set(
        "，。；：！？、）】》」』”’】,.;:!?"
            .unicodeScalars
    )

    private static let allowedSchemes: Set<String> = ["http", "https", "mailto", "thingsreminders"]

    public static func detectLinks(in text: String) -> [DetectedNoteLink] {
        guard !text.isEmpty else { return [] }
        if !text.contains(".") && !text.contains("://") && !text.contains("@") {
            return []
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var results: [DetectedNoteLink] = []
        var coveredRanges: [NSRange] = []

        // 1. Markdown links: [label](https://... or mailto:...)
        for match in markdownLinkRegex.matches(in: text, options: [], range: fullRange) {
            let label = nsText.substring(with: match.range(at: 1))
            let rawURL = nsText.substring(with: match.range(at: 2))
            guard let url = URL(string: rawURL),
                  let scheme = url.scheme?.lowercased(),
                  allowedSchemes.contains(scheme) else {
                continue
            }
            results.append(DetectedNoteLink(range: match.range, url: url, displayText: label))
            coveredRanges.append(match.range)
        }

        let taskLinks = try! NSRegularExpression(pattern: #"thingsreminders://task/[a-zA-Z0-9_-]+"#)
        for match in taskLinks.matches(in: text, range: fullRange) {
            guard !coveredRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }),
                  let url = URL(string: nsText.substring(with: match.range)) else { continue }
            results.append(DetectedNoteLink(range: match.range, url: url, displayText: url.absoluteString))
            coveredRanges.append(match.range)
        }

        // 2. Plain URLs and email addresses via NSDataDetector
        if let detector = dataDetector {
            detectorLock.lock()
            let matches = detector.matches(in: text, options: [], range: fullRange)
            detectorLock.unlock()

            for match in matches {
                if coveredRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                    continue
                }
                guard let trimmedRange = trimTrailingPunctuation(in: nsText, range: match.range) else {
                    continue
                }
                let raw = nsText.substring(with: trimmedRange)
                let lowerRaw = raw.lowercased()

                let isExplicitWeb = lowerRaw.hasPrefix("http://")
                    || lowerRaw.hasPrefix("https://")
                    || lowerRaw.hasPrefix("www.")
                let isExplicitMailto = lowerRaw.hasPrefix("mailto:")
                let isEmail = (match.url?.scheme?.lowercased() == "mailto") && raw.contains("@")

                // Skip bare filename-like false positives (e.g. AppState.swift, README.md, build.sh)
                guard isExplicitWeb || isExplicitMailto || isEmail else {
                    continue
                }

                let resolvedURL: URL?
                if lowerRaw.hasPrefix("www.") {
                    resolvedURL = URL(string: "https://\(raw)")
                } else if isExplicitMailto || isExplicitWeb {
                    resolvedURL = URL(string: raw) ?? match.url
                } else if isEmail {
                    resolvedURL = URL(string: "mailto:\(raw)") ?? match.url
                } else {
                    resolvedURL = match.url
                }

                guard let url = resolvedURL,
                      let scheme = url.scheme?.lowercased(),
                      allowedSchemes.contains(scheme) else {
                    continue
                }

                results.append(DetectedNoteLink(range: trimmedRange, url: url, displayText: raw))
            }
        }

        results.sort { $0.range.location < $1.range.location }
        return results
    }

    public static func attributedString(from text: String) -> AttributedString {
        var attributed = AttributedString(text)
        let links = detectLinks(in: text)
        for link in links {
            guard let stringRange = Range(link.range, in: text),
                  let lower = AttributedString.Index(stringRange.lowerBound, within: attributed),
                  let upper = AttributedString.Index(stringRange.upperBound, within: attributed) else {
                continue
            }
            attributed[lower..<upper].link = link.url
        }
        return attributed
    }

    private static func trimTrailingPunctuation(in nsText: NSString, range: NSRange) -> NSRange? {
        guard range.length > 0 else { return nil }
        var substring = nsText.substring(with: range)
        var trimmedLength = range.length

        while let lastScalar = substring.unicodeScalars.last {
            let shouldTrim: Bool
            if lastScalar == ")" {
                let openCount = substring.unicodeScalars.filter { $0 == "(" }.count
                let closeCount = substring.unicodeScalars.filter { $0 == ")" }.count
                shouldTrim = closeCount > openCount
            } else if lastScalar == "}" {
                let openCount = substring.unicodeScalars.filter { $0 == "{" }.count
                let closeCount = substring.unicodeScalars.filter { $0 == "}" }.count
                shouldTrim = closeCount > openCount
            } else {
                shouldTrim = trailingTrimScalars.contains(lastScalar)
            }

            guard shouldTrim else { break }
            let scalarLen = String(lastScalar).utf16.count
            substring.unicodeScalars.removeLast()
            trimmedLength -= scalarLen
            if trimmedLength <= 0 {
                return nil
            }
        }

        return NSRange(location: range.location, length: trimmedLength)
    }
}

extension ReminderItem {
    public var taskLink: String {
        let value = Data(stableLinkID.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "thingsreminders://task/" + value
    }
}
