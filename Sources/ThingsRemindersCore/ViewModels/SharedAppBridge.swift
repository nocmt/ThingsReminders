import Foundation
import Observation

/// Pure in-memory session state shared across open windows.
/// No persistent data is stored locally; all domain data lives in Apple Reminders.
@MainActor
@Observable
public final class SharedAppBridge {
    public var copiedReminderIDs: [String] = []
    public var activeDragKind: DragKind?
    public var collapsedAreaIDs: Set<String> = []
    public var collapsedSubtaskParentIDs: Set<String> = []
    public var isArchivedSectionExpanded: Bool = false
    public var manualAreaOrder: [String] = []
    public var manualProjectOrderByArea: [String: [String]] = [:]
    public var manualTaskOrderByBucket: [String: [String]] = [:]
    public var cachedLists: [ReminderList] = []
    public internal(set) var trashEntries: [TrashEntry] = []
    public internal(set) var pendingTrashIDs: Set<String> = []
    public var cachedReminders: [ReminderItem] = []
    public var hasLoadedSnapshot: Bool = false

    public var todayBadgeCount: Int = 0
    public var activeWindowIDs: Set<UUID> = []
    @ObservationIgnored public var onTodayBadgeCountChanged: (@MainActor (Int) -> Void)?

    public var globalQuickEntryHotkey: GlobalQuickEntryHotkey = .controlOptionSpace
    public var globalQuickEntryRegistrationError: String?
    public var configSyncError: String?
    @ObservationIgnored public var configReminderID: String?
    @ObservationIgnored public var configReminderListID: String?
    @ObservationIgnored public var configReminderNotesBody: String?
    @ObservationIgnored public var isSavingConfig: Bool = false
    @ObservationIgnored public var configSaveGeneration: UInt64 = 0
    @ObservationIgnored public var onGlobalQuickEntryHotkeyChanged: (@MainActor (GlobalQuickEntryHotkey) -> Void)?
    @ObservationIgnored public var onPersistGlobalQuickEntryHotkey: (@MainActor (GlobalQuickEntryHotkey) -> Void)?
    @ObservationIgnored public var onRequestGlobalQuickEntry: (@MainActor () -> Void)?

    public var currentAppVersion: String = "1.0.0"
    public var updateState: UpdateCheckState = .idle
    public var dismissedUpdateBannerVersion: String?
    @ObservationIgnored public var onCheckForUpdates: (@MainActor (Bool) -> Void)?
    @ObservationIgnored public var onOpenUpdateWindow: (@MainActor () -> Void)?

    public var visibleUpdateBannerRelease: AppReleaseInfo? {
        guard let release = updateState.availableRelease,
              dismissedUpdateBannerVersion != release.version else {
            return nil
        }
        return release
    }

    public var hiddenSystemCalendarIDs: Set<String> = []
    public var hasAttemptedCalendarAuthPrompt: Bool = false
    public var cachedSystemCalendars: [SystemCalendarInfo] = []
    public var cachedCalendarEvents: [CalendarEventItem] = []
    public var cachedEventRangeStart: Date?
    public var cachedEventRangeEnd: Date?

    public init() {}

    public func updateTodayBadgeCount(_ count: Int) {
        let clamped = max(0, count)
        guard todayBadgeCount != clamped else { return }
        todayBadgeCount = clamped
        onTodayBadgeCountChanged?(clamped)
    }

    public func setGlobalQuickEntryHotkey(_ hotkey: GlobalQuickEntryHotkey) {
        guard globalQuickEntryHotkey != hotkey else { return }
        globalQuickEntryHotkey = hotkey
        onGlobalQuickEntryHotkeyChanged?(hotkey)
        onPersistGlobalQuickEntryHotkey?(hotkey)
    }

    public func applyPersistedGlobalQuickEntryHotkey(_ hotkey: GlobalQuickEntryHotkey) {
        guard globalQuickEntryHotkey != hotkey else { return }
        globalQuickEntryHotkey = hotkey
        onGlobalQuickEntryHotkeyChanged?(hotkey)
    }

    public func pruneCollapsedAreas(validAreaNames: Set<String>) {
        let validLowercased = Set(validAreaNames.map { $0.lowercased() })
        let filtered = collapsedAreaIDs.filter { validLowercased.contains($0.lowercased()) }
        if filtered != collapsedAreaIDs {
            collapsedAreaIDs = filtered
        }
    }

    public func pruneManualAreaOrder(validAreaNames: Set<String>) {
        let validLowercased = Set(validAreaNames.map { $0.lowercased() })
        let filtered = manualAreaOrder.filter { validLowercased.contains($0.lowercased()) }
        if filtered != manualAreaOrder {
            manualAreaOrder = filtered
        }
    }

    public func pruneManualProjectOrder(validProjectIDsByArea: [String: Set<String>]) {
        var updated: [String: [String]] = [:]
        for (areaKey, order) in manualProjectOrderByArea {
            guard let validIDs = validProjectIDsByArea[areaKey] else { continue }
            let filtered = order.filter { validIDs.contains($0) }
            if !filtered.isEmpty {
                updated[areaKey] = filtered
            }
        }
        if updated != manualProjectOrderByArea {
            manualProjectOrderByArea = updated
        }
    }
}
