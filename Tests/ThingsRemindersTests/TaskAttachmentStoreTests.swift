import Foundation
import Testing
@testable import ThingsRemindersCore

struct TaskAttachmentStoreTests {
    @Test func copiesScreenshotPersistsAndRemovesIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TaskAttachmentStore(baseDirectory: root)
        let payload = Data([0x89, 0x50, 0x4E, 0x47])

        let first = try store.addCopiedData(taskID: "task/with/slashes", name: "截图.png", data: payload)
        let second = try store.addCopiedData(taskID: "task/with/slashes", name: "截图 2.png", data: payload)
        let fresh = TaskAttachmentStore(baseDirectory: root)
        #expect(try fresh.attachments(for: "task/with/slashes").map(\.id) == [second.id, first.id])
        let url = try #require(fresh.resolveURL(for: first))
        #expect(try Data(contentsOf: url) == payload)

        try fresh.remove(id: first.id)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try fresh.attachments(for: "task/with/slashes").map(\.id) == [second.id])
    }

    @Test func storesFileReferenceWithoutCopyingFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = root.appendingPathComponent("参考文档.pdf")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = TaskAttachmentStore(baseDirectory: root.appendingPathComponent("storage"))
        let attachment = try store.addFileReference(taskID: "task", url: source)
        let duplicate = try store.addFileReference(taskID: "task", url: source)
        #expect(attachment.id == duplicate.id)
        #expect(attachment.isFileReference)
        #expect(store.resolveURL(for: attachment)?.path == source.path)
        #expect(try Data(contentsOf: source) == Data("pdf".utf8))
    }
}
