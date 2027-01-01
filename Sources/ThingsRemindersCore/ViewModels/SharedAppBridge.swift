import Foundation
import Observation

/// Windows share a session and a small set of portable workspace preferences.
@MainActor
@Observable
public final class SharedAppBridge {
    public var copiedReminderIDs: [String] = []
    public var activeDragKind: DragKind?
    public var collapsedAreaIDs: Set<String> {
        get { preferences.collapsedAreaIDs }
        set { preferences.collapsedAreaIDs = newValue }
    }
    public var collapsedSubtaskParentIDs: Set<String> = []
    public var isArchivedSectionExpanded: Bool {
        get { preferences.isArchivedSectionExpanded }
        set { preferences.isArchivedSectionExpanded = newValue }
    }
    public var manualAreaOrder: [String] {
        get { preferences.manualAreaOrder }
        set { preferences.manualAreaOrder = newValue }
    }
    public var showCompletedInUserList: Bool {
        get { preferences.showCompletedInUserList }
        set { preferences.showCompletedInUserList = newValue }
    }
    public var sidebarWidth: Double {
        get { min(320, max(200, preferences.sidebarWidth)) }
        set { preferences.sidebarWidth = min(320, max(200, newValue)) }
    }
    public var focusPomodoroMinutes: Int {
        get { min(180, max(1, preferences.focusPomodoroMinutes ?? 25)) }
        set { preferences.focusPomodoroMinutes = min(180, max(1, newValue)) }
    }
    public var hasShownShortFocusWarning: Bool {
        get { preferences.hasShownShortFocusWarning ?? false }
        set { preferences.hasShownShortFocusWarning = newValue }
    }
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

    public var globalQuickEntryHotkey: GlobalQuickEntryHotkey {
        preferences.globalQuickEntryHotkey ?? .controlOptionSpace
    }
    public var globalQuickEntryRegistrationError: String?
    @ObservationIgnored public var onGlobalQuickEntryHotkeyChanged: (@MainActor (GlobalQuickEntryHotkey) -> Void)?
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

    public static let documentsPreferencesURL = URL.documentsDirectory
        .appending(path: "ThingsReminders", directoryHint: .isDirectory)
        .appending(path: "preferences.json")

    public private(set) var preferencesError: String?
    @ObservationIgnored private let preferencesFile: WorkspacePreferencesFile?
    @ObservationIgnored private var lastSaved = WorkspacePreferences()
    @ObservationIgnored private var applyingPreferences = false
    private var preferences = WorkspacePreferences() {
        didSet {
            guard !applyingPreferences, oldValue != preferences else { return }
            syncPreferences()
        }
    }

    /// Tests and previews have no filesystem side effects unless given a file.
    public init(preferencesURL: URL? = nil) {
        preferencesFile = preferencesURL.map(WorkspacePreferencesFile.init)
        syncPreferences()
    }

    public func syncPreferences() {
        guard let preferencesFile else { return }
        do {
            let merged = try preferencesFile.update(from: lastSaved, to: preferences)
            lastSaved = merged
            if merged != preferences {
                let oldShortcut = globalQuickEntryHotkey
                applyingPreferences = true
                preferences = merged
                applyingPreferences = false
                if oldShortcut != globalQuickEntryHotkey {
                    onGlobalQuickEntryHotkeyChanged?(globalQuickEntryHotkey)
                }
            }
            preferencesError = nil
        } catch {
            preferencesError = "无法读写“文稿/ThingsReminders/preferences.json”。\(error.localizedDescription)"
        }
    }

    public func updateTodayBadgeCount(_ count: Int) {
        let clamped = max(0, count)
        guard todayBadgeCount != clamped else { return }
        todayBadgeCount = clamped
        onTodayBadgeCountChanged?(clamped)
    }

    public func setGlobalQuickEntryHotkey(_ hotkey: GlobalQuickEntryHotkey) {
        let old = globalQuickEntryHotkey
        preferences.globalQuickEntryHotkey = hotkey
        if old != globalQuickEntryHotkey {
            onGlobalQuickEntryHotkeyChanged?(globalQuickEntryHotkey)
        }
    }

    /// Import a legacy configuration once without modifying its reminder.
    public func importLegacyHotkey(_ config: ReminderItem?) {
        guard preferences.globalQuickEntryHotkey == nil,
              let hotkey = AppConfigCodec.parseHotkey(from: config?.notesBody) else { return }
        setGlobalQuickEntryHotkey(hotkey)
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
