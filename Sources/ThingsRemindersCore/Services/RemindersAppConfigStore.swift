import Foundation

/// Encodes and decodes ThingsReminders app configuration stored inside a single
/// completed Apple Reminders entry so preferences sync via iCloud Reminders
/// with zero local persistence.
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

@MainActor
public enum RemindersAppConfigStore {
    private static let inboxNames: Set<String> = ["收件箱", "inbox"]

    public static func applyFetchedConfig(_ configReminder: ReminderItem?, to bridge: SharedAppBridge) {
        bridge.configReminderID = configReminder?.id
        bridge.configReminderListID = configReminder?.listID
        bridge.configReminderNotesBody = configReminder?.notesBody

        guard !bridge.isSavingConfig else { return }
        if let savedHotkey = AppConfigCodec.parseHotkey(from: configReminder?.notesBody) {
            bridge.applyPersistedGlobalQuickEntryHotkey(savedHotkey)
        }
    }

    public static func saveGlobalQuickEntryHotkey(
        _ hotkey: GlobalQuickEntryHotkey,
        store: RemindersStoreProtocol,
        bridge: SharedAppBridge
    ) async {
        guard store.authorizationState() == .fullAccess else { return }

        bridge.configSaveGeneration &+= 1
        let generation = bridge.configSaveGeneration
        bridge.isSavingConfig = true
        defer {
            if bridge.configSaveGeneration == generation {
                bridge.isSavingConfig = false
            }
        }

        do {
            var targetID = bridge.configReminderID
            var targetListID = bridge.configReminderListID
            var existingNotes = bridge.configReminderNotesBody

            if targetID == nil {
                let allReminders = try await store.fetchAllReminders()
                let partitioned = AppConfigCodec.partition(allReminders)
                if let existing = partitioned.configReminder {
                    targetID = existing.id
                    targetListID = existing.listID
                    existingNotes = existing.notesBody
                }
            }

            let notesBody = AppConfigCodec.encodeNotes(hotkey: hotkey, preserving: existingNotes)

            if let id = targetID, let listID = targetListID {
                let updatedItem = ReminderItem(
                    id: id,
                    listID: listID,
                    title: AppConfigCodec.defaultTitle,
                    notesBody: notesBody,
                    isCompleted: true,
                    completionDate: Date()
                )
                do {
                    let saved = try await store.updateReminder(updatedItem)
                    if bridge.configSaveGeneration == generation {
                        bridge.configReminderID = saved.id
                        bridge.configReminderListID = saved.listID
                        bridge.configReminderNotesBody = saved.notesBody
                        bridge.configSyncError = nil
                    }
                    return
                } catch RemindersStoreError.reminderNotFound {
                    // Deleted externally; fall through to recreate cleanly.
                    bridge.configReminderID = nil
                    bridge.configReminderListID = nil
                    bridge.configReminderNotesBody = nil
                }
            }

            let resolvedListID = await preferredConfigListID(store: store, bridge: bridge)
            let draft = ReminderDraft(
                title: AppConfigCodec.defaultTitle,
                listID: resolvedListID,
                notesBody: notesBody,
                isCompleted: true,
                completionDate: Date()
            )
            let created = try await store.createReminder(draft)
            if bridge.configSaveGeneration == generation {
                bridge.configReminderID = created.id
                bridge.configReminderListID = created.listID
                bridge.configReminderNotesBody = created.notesBody
                bridge.configSyncError = nil
            }
        } catch {
            if bridge.configSaveGeneration == generation {
                bridge.configSyncError = error.localizedDescription
            }
        }
    }

    private static func preferredConfigListID(store: RemindersStoreProtocol, bridge: SharedAppBridge) async -> String? {
        let lists = bridge.cachedLists.isEmpty ? await store.fetchLists() : bridge.cachedLists
        let writablePlain = lists.filter {
            !$0.isProjectList && !$0.isArchived && !$0.isSomeday && $0.allowsContentModifications
        }
        if let chinese = writablePlain.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == "收件箱" }) {
            return chinese.id
        }
        if let english = writablePlain.first(where: {
            inboxNames.contains($0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }) {
            return english.id
        }
        if let defaultPlain = writablePlain.first(where: { $0.isDefault }) {
            return defaultPlain.id
        }
        if let anyWritable = lists.first(where: { $0.allowsContentModifications && !$0.isArchived }) {
            return anyWritable.id
        }
        return lists.first(where: { $0.allowsContentModifications })?.id
    }
}
