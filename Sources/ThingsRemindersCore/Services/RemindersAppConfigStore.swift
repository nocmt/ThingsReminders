import Foundation

/// Keep legacy configuration entries out of task views and import their shortcut once.
public enum AppConfigCodec {
    public static let marker = "[thingsreminders:config:v1]"
    public static let defaultTitle = "[ThingsReminders 设置] 全局快捷键"
    public static let hotkeyKey = "global_quick_entry_hotkey"
    private static let headerLine = "ThingsReminders 配置项（存于 Apple 提醒事项以便同步，请勿删除）"

    public static func isConfigReminder(_ item: ReminderItem) -> Bool {
        item.notesBody.contains(marker)
    }

    public static func parseHotkey(from notes: String?) -> GlobalQuickEntryHotkey? {
        guard let notes, notes.contains(marker) else { return nil }
        let normalized = notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if key == hotkeyKey {
                let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
                return GlobalQuickEntryHotkey(rawValue: value)
            }
        }
        return nil
    }

    public static func encodeNotes(hotkey: GlobalQuickEntryHotkey, preserving existingNotes: String? = nil) -> String {
        var extraLines: [String] = []
        if let existingNotes, existingNotes.contains(marker) {
            let normalized = existingNotes
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            var passedMarker = false
            for line in normalized.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !passedMarker {
                    if trimmed.contains(marker) {
                        passedMarker = true
                    }
                    continue
                }
                guard !trimmed.isEmpty, let eq = trimmed.firstIndex(of: "=") else { continue }
                let key = trimmed[..<eq].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if key != hotkeyKey {
                    extraLines.append(trimmed)
                }
            }
        }
        var lines = [headerLine, marker]
        lines.append(contentsOf: extraLines)
        lines.append("\(hotkeyKey)=\(hotkey.rawValue)")
        return lines.joined(separator: "\n")
    }

    /// Separates user-facing reminders from config sentinel entries in a single pass.
    /// When multiple config entries exist (e.g. from multi-Mac iCloud sync), picks the newest one.
    public static func partition(_ reminders: [ReminderItem]) -> (userReminders: [ReminderItem], configReminder: ReminderItem?, trash: [TrashEntry]) {
        var trash: [TrashEntry] = []
        var userReminders: [ReminderItem] = []
        userReminders.reserveCapacity(reminders.count)
        var newestConfig: ReminderItem?

        for item in reminders {
            if let entry = TrashEntry(record: item) {
                trash.append(entry)
            } else if isConfigReminder(item) {
                if let current = newestConfig {
                    let itemDate = item.completionDate ?? item.creationDate ?? .distantPast
                    let currentDate = current.completionDate ?? current.creationDate ?? .distantPast
                    if itemDate > currentDate || (itemDate == currentDate && item.id > current.id) {
                        newestConfig = item
                    }
                } else {
                    newestConfig = item
                }
            } else {
                userReminders.append(item)
            }
        }

        return (userReminders, newestConfig, trash.sorted { $0.deletedAt > $1.deletedAt })
    }
}
