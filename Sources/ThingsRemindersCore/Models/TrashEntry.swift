import Foundation

/// A reversible transition on the original reminder. Only the fields displaced by
/// completion and the detached child links are stored alongside the ordinary notes.
public struct TrashEntry: Identifiable, Equatable, Sendable {
    private struct Metadata: Codable, Equatable, Sendable {
        let token: UUID
        let deletedAt: Date
        let wasCompleted: Bool
        let completionDate: Date?
        let recurrence: RecurrenceRule?
        let childLinks: [String]
    }

    private static let prefix = "[thingsreminders:trash:v1:"
    private let metadata: Metadata
    public let item: ReminderItem
    public var id: String { item.id }
    public var deletedAt: Date { metadata.deletedAt }
    var token: UUID { metadata.token }
    var childLinks: [String] { metadata.childLinks }

    init(item: ReminderItem, deletedAt: Date = Date(), children: [ReminderItem] = []) {
        self.item = item
        metadata = Metadata(token: UUID(), deletedAt: deletedAt, wasCompleted: item.isCompleted,
                            completionDate: item.completionDate, recurrence: item.recurrenceRule,
                            childLinks: children.map(\.stableLinkID))
    }

    init?(record: ReminderItem) {
        guard record.notesBody.hasPrefix(Self.prefix) else { return nil }
        let lines = record.notesBody.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = lines.first, first.last == "]",
              let bytes = Data(base64Encoded: String(first.dropFirst(Self.prefix.count).dropLast())),
              let metadata = try? JSONDecoder().decode(Metadata.self, from: bytes) else { return nil }
        self.metadata = metadata
        var original = record
        original.notesBody = lines.count == 2 ? String(lines[1]) : ""
        original.isCompleted = metadata.wasCompleted
        original.completionDate = metadata.completionDate
        original.recurrenceRule = metadata.recurrence
        item = original
    }

    func markedNotes(_ notes: String?) throws -> String {
        let header = Self.prefix + (try JSONEncoder().encode(metadata)).base64EncodedString() + "]"
        guard let notes, !notes.isEmpty else { return header }
        return header + "\n" + notes
    }

    func record() throws -> ReminderItem {
        var record = item
        record.notesBody = try markedNotes(item.notesBody)
        record.recurrenceRule = nil
        record.isCompleted = true
        record.completionDate = deletedAt
        return record
    }
}
