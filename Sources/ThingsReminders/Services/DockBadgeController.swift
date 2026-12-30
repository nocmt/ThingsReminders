import AppKit
import Foundation
import ThingsRemindersCore

@MainActor
final class DockBadgeController {
    private let store: RemindersStoreProtocol
    private let bridge: SharedAppBridge
    private var isStarted: Bool = false
    private var defaultObserverTokens: [NSObjectProtocol] = []
    private var workspaceObserverTokens: [NSObjectProtocol] = []
    private var storeObserverToken: UUID?
    private var refreshDebounceTask: Task<Void, Never>?

    init(store: RemindersStoreProtocol, bridge: SharedAppBridge) {
        self.store = store
        self.bridge = bridge
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        bridge.onTodayBadgeCountChanged = { [weak self] count in
            self?.applyBadge(count: count)
        }
        applyBadge(count: bridge.todayBadgeCount)

        let center = NotificationCenter.default
        let launchToken = center.addObserver(
            forName: NSApplication.didFinishLaunchingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyBadge(count: self.bridge.todayBadgeCount)
                if self.store.authorizationState() == .fullAccess
                    && !self.bridge.hasLoadedSnapshot
                    && self.bridge.activeWindowIDs.isEmpty {
                    await self.refreshFromStore()
                }
            }
        }
        let activeToken = center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.reconcileFromSnapshot()
                if self.bridge.activeWindowIDs.isEmpty && self.store.authorizationState() == .fullAccess {
                    self.scheduleDebouncedRefresh()
                }
            }
        }
        let dayChangedToken = center.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.reconcileFromSnapshot()
                if self.bridge.activeWindowIDs.isEmpty && self.store.authorizationState() == .fullAccess {
                    self.scheduleDebouncedRefresh()
                }
            }
        }
        defaultObserverTokens = [launchToken, activeToken, dayChangedToken]

        let wakeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.reconcileFromSnapshot()
                if self.bridge.activeWindowIDs.isEmpty && self.store.authorizationState() == .fullAccess {
                    self.scheduleDebouncedRefresh()
                }
            }
        }
        workspaceObserverTokens = [wakeToken]

        storeObserverToken = store.startObservingChanges { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.bridge.activeWindowIDs.isEmpty {
                    self.scheduleDebouncedRefresh()
                }
            }
        }
    }

    func stop() {
        refreshDebounceTask?.cancel()
        refreshDebounceTask = nil
        for token in defaultObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        defaultObserverTokens.removeAll()
        for token in workspaceObserverTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        workspaceObserverTokens.removeAll()
        if let storeObserverToken {
            store.stopObservingChanges(storeObserverToken)
            self.storeObserverToken = nil
        }
        bridge.onTodayBadgeCountChanged = nil
        isStarted = false
    }

    func reconcileFromSnapshot() {
        guard store.authorizationState() == .fullAccess else {
            bridge.updateTodayBadgeCount(0)
            applyBadge(count: 0)
            return
        }
        guard bridge.hasLoadedSnapshot else { return }
        let count = AppState.todayBadgeCount(
            lists: bridge.cachedLists,
            reminders: bridge.cachedReminders
        )
        bridge.updateTodayBadgeCount(count)
        applyBadge(count: count)
    }

    func refreshFromStore() async {
        guard store.authorizationState() == .fullAccess else {
            bridge.updateTodayBadgeCount(0)
            applyBadge(count: 0)
            return
        }
        do {
            async let fetchedLists = store.fetchLists()
            async let fetchedReminders = store.fetchAllReminders()
            let (lists, reminders) = try await (fetchedLists, fetchedReminders)
            let partitioned = AppConfigCodec.partition(reminders)
            RemindersAppConfigStore.applyFetchedConfig(partitioned.configReminder, to: bridge)
            bridge.cachedLists = lists
            bridge.cachedReminders = partitioned.userReminders
            bridge.hasLoadedSnapshot = true
            let count = AppState.todayBadgeCount(lists: lists, reminders: partitioned.userReminders)
            bridge.updateTodayBadgeCount(count)
            applyBadge(count: count)
        } catch {
            // Leave the existing Dock badge intact on transient background fetch failures.
        }
    }

    private func scheduleDebouncedRefresh() {
        refreshDebounceTask?.cancel()
        refreshDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.refreshFromStore()
        }
    }

    private func applyBadge(count: Int) {
        guard let app = NSApp else { return }
        let label = AppState.dockBadgeLabel(for: count)
        if app.dockTile.badgeLabel != label {
            app.dockTile.badgeLabel = label
            app.dockTile.display()
        }
    }
}
