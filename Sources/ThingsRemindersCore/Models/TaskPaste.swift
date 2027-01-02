import Foundation

public struct TaskPaste: Identifiable {
    public let id = UUID()
    public let text: String
    public let location: TaskLocation
    public var rows: [Row] = []

    public struct Row: Identifiable {
        public let id: Int
        public let title: String
        public let depth: Int
        public let parent: Int?
        public let completed: Bool
        public let recognition: TaskDateRecognition?
    }

    public init(_ text: String, location: TaskLocation, now: Date = Date(), contextDay: Date? = nil, calendar: Calendar = .current) {
        self.text = text
        self.location = location
        var ancestors: [(indent: Int, id: Int)] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let indent = raw.prefix(while: \.isWhitespace).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let line = raw.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(?:[-*+•]\s+|\d+(?:\.(?!\d)|[)、])\s*)"#, with: "", options: .regularExpression)
            let title = line.replacingOccurrences(of: #"^\[[ xX]\]\s*"#, with: "", options: .regularExpression)
            guard !title.isEmpty else { continue }
            while let last = ancestors.last, last.indent >= indent { ancestors.removeLast() }
            let id = rows.count
            rows.append(Row(id: id, title: title, depth: ancestors.count, parent: ancestors.last?.id,
                            completed: line.lowercased().hasPrefix("[x]"),
                            recognition: TaskDateRecognition.parse(title, now: now, contextDay: contextDay, calendar: calendar)))
            ancestors.append((indent, id))
        }
    }
}
