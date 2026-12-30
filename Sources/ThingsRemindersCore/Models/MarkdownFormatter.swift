import Foundation

public enum MarkdownFormatter {
    public static func wrapSelection(
        text: String,
        selectedRange: NSRange,
        prefix: String,
        suffix: String
    ) -> (text: String, selectedRange: NSRange) {
        let nsText = text as NSString
        let clamped = clampRange(selectedRange, length: nsText.length)
        let prefixLen = (prefix as NSString).length
        let suffixLen = (suffix as NSString).length

        // Unwrap if the selection itself starts with prefix and ends with suffix.
        if clamped.length >= prefixLen + suffixLen {
            let selected = nsText.substring(with: clamped)
            if selected.hasPrefix(prefix), selected.hasSuffix(suffix) {
                let innerRange = NSRange(
                    location: clamped.location + prefixLen,
                    length: clamped.length - prefixLen - suffixLen
                )
                let inner = nsText.substring(with: innerRange)
                let mutable = NSMutableString(string: text)
                mutable.replaceCharacters(in: clamped, with: inner)
                return (
                    mutable as String,
                    NSRange(location: clamped.location, length: innerRange.length)
                )
            }
        }

        // Unwrap if the text immediately surrounding the selection matches prefix and suffix.
        if clamped.location >= prefixLen, clamped.location + clamped.length + suffixLen <= nsText.length {
            let beforeRange = NSRange(location: clamped.location - prefixLen, length: prefixLen)
            let afterRange = NSRange(location: clamped.location + clamped.length, length: suffixLen)
            if nsText.substring(with: beforeRange) == prefix,
               nsText.substring(with: afterRange) == suffix {
                let mutable = NSMutableString(string: text)
                mutable.deleteCharacters(in: afterRange)
                mutable.deleteCharacters(in: beforeRange)
                return (
                    mutable as String,
                    NSRange(location: clamped.location - prefixLen, length: clamped.length)
                )
            }
        }

        // Wrap selection (or insert empty pair with caret inside).
        let inner = nsText.substring(with: clamped)
        let replacement = prefix + inner + suffix
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: clamped, with: replacement)
        return (
            mutable as String,
            NSRange(location: clamped.location + prefixLen, length: clamped.length)
        )
    }

    public static func toggleLinePrefix(
        text: String,
        selectedRange: NSRange,
        prefix: String
    ) -> (text: String, selectedRange: NSRange) {
        let nsText = text as NSString
        let clamped = clampRange(selectedRange, length: nsText.length)
        let linesRange = expandedLineRange(in: nsText, for: clamped)
        let block = nsText.substring(with: linesRange)
        let lines = splitLinesPreservingNewlines(block)
        let prefixLen = (prefix as NSString).length

        let candidateIndices: [Int]
        let nonEmptyIndices = lines.indices.filter { !lines[$0].content.trimmingCharacters(in: .whitespaces).isEmpty }
        if !nonEmptyIndices.isEmpty {
            candidateIndices = nonEmptyIndices
        } else {
            candidateIndices = Array(lines.indices)
        }

        func leadingIndentLength(_ content: String) -> Int {
            let indent = content.prefix(while: { $0 == " " || $0 == "\t" })
            return (String(indent) as NSString).length
        }

        func hasPrefixAfterIndent(_ content: String) -> Bool {
            let stripped = content.drop(while: { $0 == " " || $0 == "\t" })
            return stripped.hasPrefix(prefix)
        }

        let shouldRemove = !candidateIndices.isEmpty && candidateIndices.allSatisfy { hasPrefixAfterIndent(lines[$0].content) }

        var newLocation = clamped.location
        var newEnd = clamped.location + clamped.length
        var cursor = linesRange.location
        var updatedBlock = ""
        let candidateSet = Set(candidateIndices)

        for (idx, line) in lines.enumerated() {
            let indentLen = leadingIndentLength(line.content)
            let lineStart = cursor
            let editPos = lineStart + indentLen
            let lineTotalLen = (line.content as NSString).length + (line.newline as NSString).length

            var newContent = line.content
            var delta = 0

            if shouldRemove {
                if candidateSet.contains(idx), hasPrefixAfterIndent(line.content) {
                    let mutable = NSMutableString(string: line.content)
                    mutable.deleteCharacters(in: NSRange(location: indentLen, length: prefixLen))
                    newContent = mutable as String
                    delta = -prefixLen
                }
            } else if candidateSet.contains(idx) {
                let mutable = NSMutableString(string: line.content)
                mutable.insert(prefix, at: indentLen)
                newContent = mutable as String
                delta = prefixLen
            }

            if delta != 0 {
                if editPos < newLocation || (editPos == newLocation && delta > 0 && idx == 0) {
                    newLocation = max(lineStart, newLocation + delta)
                } else if shouldRemove && newLocation > editPos && newLocation < editPos + prefixLen {
                    newLocation = editPos
                }

                if editPos <= newEnd {
                    if shouldRemove && newEnd > editPos && newEnd < editPos + prefixLen {
                        newEnd = editPos
                    } else if editPos < newEnd || (editPos == newEnd && delta > 0 && clamped.length == 0) {
                        newEnd = max(lineStart, newEnd + delta)
                    }
                }
            }

            updatedBlock += newContent + line.newline
            cursor += lineTotalLen
        }

        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: linesRange, with: updatedBlock)
        let resultLen = mutable.length
        let finalLoc = max(0, min(newLocation, resultLen))
        let finalEnd = max(finalLoc, min(newEnd, resultLen))
        return (mutable as String, NSRange(location: finalLoc, length: finalEnd - finalLoc))
    }

    public static func indentLines(
        text: String,
        selectedRange: NSRange,
        indent: String = "  "
    ) -> (text: String, selectedRange: NSRange) {
        let nsText = text as NSString
        let clamped = clampRange(selectedRange, length: nsText.length)
        let linesRange = expandedLineRange(in: nsText, for: clamped)
        let block = nsText.substring(with: linesRange)
        let lines = splitLinesPreservingNewlines(block)
        let indentLen = (indent as NSString).length

        var newLocation = clamped.location
        var newEnd = clamped.location + clamped.length
        var cursor = linesRange.location
        var updatedBlock = ""

        for (idx, line) in lines.enumerated() {
            let lineStart = cursor
            let lineTotalLen = (line.content as NSString).length + (line.newline as NSString).length
            updatedBlock += indent + line.content + line.newline

            if idx == 0 {
                newLocation += indentLen
                newEnd += indentLen
            } else {
                if lineStart < newEnd {
                    newEnd += indentLen
                }
            }
            cursor += lineTotalLen
        }

        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: linesRange, with: updatedBlock)
        let resultLen = mutable.length
        let finalLoc = max(0, min(newLocation, resultLen))
        let finalEnd = max(finalLoc, min(newEnd, resultLen))
        return (mutable as String, NSRange(location: finalLoc, length: finalEnd - finalLoc))
    }

    public static func outdentLines(
        text: String,
        selectedRange: NSRange,
        indent: String = "  "
    ) -> (text: String, selectedRange: NSRange) {
        let nsText = text as NSString
        let clamped = clampRange(selectedRange, length: nsText.length)
        let linesRange = expandedLineRange(in: nsText, for: clamped)
        let block = nsText.substring(with: linesRange)
        let lines = splitLinesPreservingNewlines(block)
        let maxSpaces = max(1, (indent as NSString).length)

        var newLocation = clamped.location
        var newEnd = clamped.location + clamped.length
        var cursor = linesRange.location
        var updatedBlock = ""

        for line in lines {
            let lineStart = cursor
            let nsLine = line.content as NSString
            let lineTotalLen = nsLine.length + (line.newline as NSString).length

            var removeCount = 0
            if line.content.hasPrefix("\t") {
                removeCount = 1
            } else if line.content.hasPrefix(indent) {
                removeCount = (indent as NSString).length
            } else {
                var spaces = 0
                for ch in line.content {
                    if ch == " " && spaces < maxSpaces {
                        spaces += 1
                    } else {
                        break
                    }
                }
                removeCount = spaces
            }

            let newContent: String
            if removeCount > 0 {
                newContent = nsLine.substring(from: removeCount)
                if lineStart < newLocation {
                    newLocation = max(lineStart, newLocation - removeCount)
                }
                if lineStart < newEnd {
                    newEnd = max(lineStart, newEnd - removeCount)
                }
            } else {
                newContent = line.content
            }

            updatedBlock += newContent + line.newline
            cursor += lineTotalLen
        }

        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: linesRange, with: updatedBlock)
        let resultLen = mutable.length
        let finalLoc = max(0, min(newLocation, resultLen))
        let finalEnd = max(finalLoc, min(newEnd, resultLen))
        return (mutable as String, NSRange(location: finalLoc, length: finalEnd - finalLoc))
    }

    // MARK: - Helpers

    private struct LinePiece {
        let content: String
        let newline: String
    }

    private static func clampRange(_ range: NSRange, length: Int) -> NSRange {
        let loc = max(0, min(range.location == NSNotFound ? 0 : range.location, length))
        let maxLen = max(0, length - loc)
        let len = max(0, min(range.length, maxLen))
        return NSRange(location: loc, length: len)
    }

    private static func expandedLineRange(in nsText: NSString, for range: NSRange) -> NSRange {
        let length = nsText.length
        if length == 0 {
            return NSRange(location: 0, length: 0)
        }
        // If caret sits right at end after a trailing newline, keep it on that empty final line.
        if range.length == 0 && range.location == length {
            let lastChar = nsText.character(at: length - 1)
            if lastChar == 0x0A || lastChar == 0x0D {
                return NSRange(location: length, length: 0)
            }
        }
        // Avoid dragging in the next line when selection ends right after a newline.
        var queryRange = range
        if range.length > 0 {
            let lastIdx = range.location + range.length - 1
            let lastChar = nsText.character(at: lastIdx)
            if lastChar == 0x0A || lastChar == 0x0D {
                queryRange = NSRange(location: range.location, length: range.length - 1)
            }
        }
        return nsText.lineRange(for: queryRange)
    }

    private static func splitLinesPreservingNewlines(_ block: String) -> [LinePiece] {
        if block.isEmpty {
            return [LinePiece(content: "", newline: "")]
        }
        var pieces: [LinePiece] = []
        let nsBlock = block as NSString
        var index = 0
        while index < nsBlock.length {
            let lineRange = nsBlock.lineRange(for: NSRange(location: index, length: 0))
            var contentEnd = lineRange.location + lineRange.length
            var newline = ""
            if contentEnd >= 2,
               nsBlock.character(at: contentEnd - 2) == 0x0D,
               nsBlock.character(at: contentEnd - 1) == 0x0A {
                newline = "\r\n"
                contentEnd -= 2
            } else if contentEnd >= 1 {
                let last = nsBlock.character(at: contentEnd - 1)
                if last == 0x0A {
                    newline = "\n"
                    contentEnd -= 1
                } else if last == 0x0D {
                    newline = "\r"
                    contentEnd -= 1
                }
            }
            let content = nsBlock.substring(with: NSRange(location: lineRange.location, length: contentEnd - lineRange.location))
            pieces.append(LinePiece(content: content, newline: newline))
            index = lineRange.location + lineRange.length
        }
        return pieces
    }
}
