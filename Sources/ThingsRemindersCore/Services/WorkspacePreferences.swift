import Foundation

/// Only portable preferences belong here. EventKit identifiers are local to a Mac.
struct WorkspacePreferences: Codable, Equatable, Sendable {
    var version = 1
    var globalQuickEntryHotkey: GlobalQuickEntryHotkey?
    var manualAreaOrder: [String] = []
    var collapsedAreaIDs: Set<String> = []
    var isArchivedSectionExpanded = false
    var showCompletedInUserList = false
    var sidebarWidth: Double = 239
    var focusPomodoroMinutes: Int?
    var hasShownShortFocusWarning: Bool?

    /// Keep unrelated changes that arrived from another window, process or iCloud.
    mutating func mergeChanges(from previous: Self, to next: Self) {
        if previous.globalQuickEntryHotkey != next.globalQuickEntryHotkey {
            globalQuickEntryHotkey = next.globalQuickEntryHotkey
        }
        if previous.manualAreaOrder != next.manualAreaOrder { manualAreaOrder = next.manualAreaOrder }
        if previous.collapsedAreaIDs != next.collapsedAreaIDs { collapsedAreaIDs = next.collapsedAreaIDs }
        if previous.isArchivedSectionExpanded != next.isArchivedSectionExpanded {
            isArchivedSectionExpanded = next.isArchivedSectionExpanded
        }
        if previous.showCompletedInUserList != next.showCompletedInUserList {
            showCompletedInUserList = next.showCompletedInUserList
        }
        if previous.sidebarWidth != next.sidebarWidth { sidebarWidth = next.sidebarWidth }
        if previous.focusPomodoroMinutes != next.focusPomodoroMinutes {
            focusPomodoroMinutes = next.focusPomodoroMinutes
        }
        if previous.hasShownShortFocusWarning != next.hasShownShortFocusWarning {
            hasShownShortFocusWarning = next.hasShownShortFocusWarning
        }
    }
}

struct WorkspacePreferencesFile: Sendable {
    let url: URL

    enum FileError: LocalizedError {
        case unsupportedVersion
        var errorDescription: String? { "偏好文件版本不兼容，已保留原文件。" }
    }

    private func read(_ location: URL) throws -> WorkspacePreferences {
        let data = try Data(contentsOf: location)
        let value = try JSONDecoder().decode(WorkspacePreferences.self, from: data)
        guard value.version == 1 else { throw FileError.unsupportedVersion }
        return value
    }

    /// Coordinate the entire read/modify/write. A damaged or newer file is never
    /// replaced with defaults, even when a user changes a setting after launch.
    func update(from previous: WorkspacePreferences, to next: WorkspacePreferences) throws -> WorkspacePreferences {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var result: Result<WorkspacePreferences, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { location in
            result = Result {
                let current: WorkspacePreferences?
                do {
                    current = try read(location)
                } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                    current = nil
                }
                var merged = current ?? next
                merged.mergeChanges(from: previous, to: next)
                if merged != current {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    try encoder.encode(merged).write(to: location, options: .atomic)
                }
                return merged
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
}
