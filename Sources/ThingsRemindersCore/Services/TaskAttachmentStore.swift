import Foundation
import UniformTypeIdentifiers

public enum TaskAttachmentKind: String, Codable, Hashable, Sendable {
    case image
    case file
}

public struct TaskAttachment: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let taskID: String
    public let kind: TaskAttachmentKind
    public let name: String
    public let createdAt: Date
    public let storedPath: String?
    public let referencePath: String?
    public let bookmarkData: Data?

    public init(
        id: UUID = UUID(),
        taskID: String,
        kind: TaskAttachmentKind,
        name: String,
        createdAt: Date = Date(),
        storedPath: String? = nil,
        referencePath: String? = nil,
        bookmarkData: Data? = nil
    ) {
        self.id = id
        self.taskID = taskID
        self.kind = kind
        self.name = name
        self.createdAt = createdAt
        self.storedPath = storedPath
        self.referencePath = referencePath
        self.bookmarkData = bookmarkData
    }

    public var isFileReference: Bool {
        referencePath != nil
    }
}

public final class TaskAttachmentStore {
    public static let shared = TaskAttachmentStore()

    public let baseDirectory: URL
    private let fileManager: FileManager

    public init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
            self.baseDirectory = documents.appendingPathComponent("ThingsReminders", isDirectory: true)
        }
    }

    public var indexURL: URL {
        baseDirectory.appendingPathComponent("attachments.json")
    }

    public func load() throws -> [TaskAttachment] {
        guard fileManager.fileExists(atPath: indexURL.path) else { return [] }
        let data = try Data(contentsOf: indexURL)
        return try JSONDecoder().decode([TaskAttachment].self, from: data)
    }

    public func attachments(for taskID: String) throws -> [TaskAttachment] {
        try load()
            .filter { $0.taskID == taskID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func addCopiedData(taskID: String, name: String, data: Data,
                              fileExtension: String = "png") throws -> TaskAttachment {
        let id = UUID()
        let safeExtension = fileExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let ext = safeExtension.isEmpty ? "dat" : safeExtension
        let relativePath = "attachments/\(safeTaskComponent(taskID))/\(id.uuidString).\(ext)"
        let destination = baseDirectory.appendingPathComponent(relativePath)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)

        let attachment = TaskAttachment(
            id: id,
            taskID: taskID,
            kind: ext == "png" || ext == "jpg" || ext == "jpeg" || ext == "gif" || ext == "heic" ? .image : .file,
            name: name,
            storedPath: relativePath
        )
        do {
            var all = try load()
            all.append(attachment)
            try save(all)
            return attachment
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    public func addFileReference(taskID: String, url: URL) throws -> TaskAttachment {
        var all = try load()
        if let existing = all.first(where: { $0.taskID == taskID && $0.referencePath == url.path }) {
            return existing
        }
        let bookmark = (try? url.bookmarkData(options: [.withSecurityScope],
                                              includingResourceValuesForKeys: nil,
                                              relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        let type = UTType(filenameExtension: url.pathExtension)
        let attachment = TaskAttachment(
            taskID: taskID,
            kind: type?.conforms(to: .image) == true ? .image : .file,
            name: url.lastPathComponent,
            referencePath: url.path,
            bookmarkData: bookmark
        )
        all.append(attachment)
        try save(all)
        return attachment
    }

    public func remove(id: UUID) throws {
        var all = try load()
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        let removed = all.remove(at: index)
        if let storedPath = removed.storedPath {
            try? fileManager.removeItem(at: baseDirectory.appendingPathComponent(storedPath))
        }
        try save(all)
    }

    public func resolveURL(for attachment: TaskAttachment) -> URL? {
        if let storedPath = attachment.storedPath {
            let url = baseDirectory.appendingPathComponent(storedPath)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        }
        if let referencePath = attachment.referencePath,
           fileManager.fileExists(atPath: referencePath) {
            return URL(fileURLWithPath: referencePath)
        }
        guard let bookmarkData = attachment.bookmarkData else { return nil }
        var stale = false
        if let resolved = try? URL(resolvingBookmarkData: bookmarkData, options: [.withSecurityScope],
                                   relativeTo: nil, bookmarkDataIsStale: &stale),
           fileManager.fileExists(atPath: resolved.path) {
            return resolved
        }
        if let resolved = try? URL(resolvingBookmarkData: bookmarkData, options: [],
                                   relativeTo: nil, bookmarkDataIsStale: &stale),
           fileManager.fileExists(atPath: resolved.path) {
            return resolved
        }
        return nil
    }

    private func save(_ attachments: [TaskAttachment]) throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(attachments)
        try data.write(to: indexURL, options: .atomic)
    }

    private func safeTaskComponent(_ taskID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = taskID.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let raw = String(scalars)
        return String(raw.prefix(80)).isEmpty ? "task" : String(raw.prefix(80))
    }
}
