import Foundation

public struct MarkdownOutlineNode: Identifiable, Equatable, Sendable {
    public let id: Int
    public let level: Int
    public let title: String
    public let content: String
    public let children: [MarkdownOutlineNode]

    public init(id: Int, level: Int, title: String, content: String, children: [MarkdownOutlineNode]) {
        self.id = id
        self.level = level
        self.title = title
        self.content = content
        self.children = children
    }
}

public struct MarkdownOutlineDocument: Equatable, Sendable {
    public let preamble: String
    public let nodes: [MarkdownOutlineNode]

    public init(preamble: String, nodes: [MarkdownOutlineNode]) {
        self.preamble = preamble
        self.nodes = nodes
    }

    public var isEmpty: Bool {
        preamble.isEmpty && nodes.isEmpty
    }
}

public enum MarkdownOutline {
    private final class Builder {
        let id: Int
        let level: Int
        let title: String
        var contentLines: [String] = []
        var children: [Builder] = []

        init(id: Int, level: Int, title: String) {
            self.id = id
            self.level = level
            self.title = title
        }

        func freeze() -> MarkdownOutlineNode {
            MarkdownOutlineNode(
                id: id,
                level: level,
                title: title,
                content: trimmedBlock(contentLines),
                children: children.map { $0.freeze() }
            )
        }
    }

    public static func parse(_ markdown: String) -> MarkdownOutlineDocument {
        let lines = markdown.components(separatedBy: "\n")
        var roots: [Builder] = []
        var stack: [Builder] = []
        var preamble: [String] = []

        for (index, line) in lines.enumerated() {
            if let heading = heading(from: line) {
                while let last = stack.last, last.level >= heading.level {
                    let finished = stack.removeLast()
                    if let parent = stack.last {
                        parent.children.append(finished)
                    } else {
                        roots.append(finished)
                    }
                }
                stack.append(Builder(id: index, level: heading.level, title: heading.title))
            } else if let current = stack.last {
                current.contentLines.append(line)
            } else {
                preamble.append(line)
            }
        }

        while let finished = stack.popLast() {
            if let parent = stack.last {
                parent.children.append(finished)
            } else {
                roots.append(finished)
            }
        }

        return MarkdownOutlineDocument(
            preamble: trimmedBlock(preamble),
            nodes: roots.map { $0.freeze() }
        )
    }

    private static func heading(from line: String) -> (level: Int, title: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix(while: { $0 == "#" })
        guard (1...6).contains(hashes.count) else { return nil }
        let remainder = trimmed.dropFirst(hashes.count)
        guard remainder.first?.isWhitespace == true else { return nil }
        var title = remainder.trimmingCharacters(in: .whitespaces)
        while title.hasSuffix("#") {
            title.removeLast()
        }
        title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (hashes.count, title)
    }

    private static func trimmedBlock(_ lines: [String]) -> String {
        var start = 0
        var end = lines.count
        while start < end, lines[start].trimmingCharacters(in: .whitespaces).isEmpty { start += 1 }
        while end > start, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        return lines[start..<end].joined(separator: "\n")
    }
}
