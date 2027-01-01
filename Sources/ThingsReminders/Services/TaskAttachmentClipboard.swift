import AppKit
import Foundation
import ThingsRemindersCore

extension Notification.Name {
    static let taskAttachmentsDidChange = Notification.Name("ThingsReminders.taskAttachmentsDidChange")
}

enum TaskAttachmentClipboardError: LocalizedError {
    case noScreenshot

    var errorDescription: String? {
        switch self {
        case .noScreenshot:
            return "剪贴板中没有可粘贴的截图。"
        }
    }
}

@MainActor
enum TaskAttachmentClipboard {
    private static let nameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter
    }()

    static var containsScreenshot: Bool {
        screenshotData() != nil
    }

    @discardableResult
    static func pasteScreenshot(to taskID: String) throws -> TaskAttachment {
        guard let data = screenshotData() else {
            throw TaskAttachmentClipboardError.noScreenshot
        }
        let name = "截图 \(nameFormatter.string(from: Date())).png"
        let attachment = try TaskAttachmentStore.shared.addCopiedData(
            taskID: taskID,
            name: name,
            data: data,
            fileExtension: "png"
        )
        NotificationCenter.default.post(
            name: .taskAttachmentsDidChange,
            object: taskID
        )
        return attachment
    }

    private static func screenshotData() -> Data? {
        let pasteboard = NSPasteboard.general

        // Screenshot tools normally publish PNG directly. Keeping that payload
        // avoids NSImage -> TIFF -> PNG re-encoding and preserves native pixels.
        if let png = pasteboard.data(forType: .png) {
            return png
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            return png
        }
        guard let image = pasteboard.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}
