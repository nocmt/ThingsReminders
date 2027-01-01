import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct WorkspacePreferencesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var file: URL { folder.appending(path: "ThingsReminders/preferences.json") }

    @Test func portableSettingsSurviveRestartWithoutSavingTasks() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = SharedAppBridge(preferencesURL: file)
        bridge.collapsedAreaIDs.insert("生活")
        bridge.manualAreaOrder = ["工作", "生活"]
        bridge.isArchivedSectionExpanded = true
        bridge.showCompletedInUserList = true
        bridge.sidebarWidth = 277
        bridge.focusPomodoroMinutes = 45
        bridge.hasShownShortFocusWarning = true
        bridge.cachedReminders = [ReminderItem(id: "private-id", listID: "list", title: "Private task")]
        bridge.manualTaskOrderByBucket["list"] = ["private-id"]
        bridge.setGlobalQuickEntryHotkey(.commandShiftSpace)
        #expect(bridge.preferencesError == nil)
        let json = try String(contentsOf: file, encoding: .utf8)
        #expect(!json.contains("Private task") && !json.contains("private-id"))
        let other = SharedAppBridge(preferencesURL: file)
        #expect(other.manualAreaOrder == ["工作", "生活"])
        #expect(other.collapsedAreaIDs == ["生活"])
        #expect(other.showCompletedInUserList && other.isArchivedSectionExpanded)
        #expect(other.sidebarWidth == 277)
        #expect(other.focusPomodoroMinutes == 45)
        #expect(other.hasShownShortFocusWarning)
        #expect(other.globalQuickEntryHotkey == .commandShiftSpace)
        other.sidebarWidth = 680
        #expect(other.sidebarWidth == 320)
        other.sidebarWidth = 0
        #expect(other.sidebarWidth == 200)
        other.focusPomodoroMinutes = 999
        #expect(other.focusPomodoroMinutes == 180)
        other.focusPomodoroMinutes = 0
        #expect(other.focusPomodoroMinutes == 1)
    }

    @Test func delayedRemindersSyncDoesNotEraseCloudPreferences() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = SharedAppBridge(preferencesURL: file)
        bridge.manualAreaOrder = ["Work", "Home"]
        bridge.collapsedAreaIDs = ["Work"]
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "in", title: "Inbox", isDefault: true)]
        let state = AppState(store: store, bridge: bridge)
        await state.bootstrap()
        store.lists += [ReminderList(id: "home", title: "Home"), ReminderList(id: "work", title: "Work/Reports")]
        await state.refresh()
        #expect(state.areaGroups.map(\.name) == ["Work", "Home"])
        #expect(state.collapsedAreaIDs == ["Work"])
        #expect(SharedAppBridge(preferencesURL: file).manualAreaOrder == ["Work", "Home"])
    }

    @Test func externalChangesMergeAndUpdateRegisteredHotkeyOnce() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = SharedAppBridge(preferencesURL: file)
        let second = SharedAppBridge(preferencesURL: file)
        var events: [GlobalQuickEntryHotkey] = []
        second.onGlobalQuickEntryHotkeyChanged = { events.append($0) }
        first.setGlobalQuickEntryHotkey(.disabled)
        second.sidebarWidth = 251
        #expect(events == [.disabled])
        first.syncPreferences()
        #expect(first.sidebarWidth == 251)
        #expect(first.globalQuickEntryHotkey == .disabled)
        second.syncPreferences()
        #expect(events == [.disabled])
    }

    @Test func unreadableAndFutureFilesArePreservedAndRetryWorks() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = SharedAppBridge(preferencesURL: file)
        var future = WorkspacePreferences()
        future.version = 2
        for bytes in [Data("invalid".utf8), try JSONEncoder().encode(future)] {
            try bytes.write(to: file)
            let session = SharedAppBridge(preferencesURL: file)
            #expect(session.preferencesError != nil)
            session.sidebarWidth = 278
            #expect(try Data(contentsOf: file) == bytes)
        }
        try FileManager.default.removeItem(at: file)
        bridge.sidebarWidth = 278
        #expect(bridge.preferencesError == nil)
        #expect(SharedAppBridge(preferencesURL: file).sidebarWidth == 278)
    }

    @Test func folderBlockedByRegularFileKeepsPreferencesInMemory() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let blocked = file.deletingLastPathComponent()
        try Data([42]).write(to: blocked)
        let session = SharedAppBridge(preferencesURL: file)
        session.showCompletedInUserList = true
        #expect(session.showCompletedInUserList && session.preferencesError != nil)
        #expect(try Data(contentsOf: blocked) == Data([42]))
        try FileManager.default.removeItem(at: blocked)
        session.syncPreferences()
        #expect(session.preferencesError == nil)
        #expect(SharedAppBridge(preferencesURL: file).showCompletedInUserList)
    }
}
