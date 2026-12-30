import AppKit
import SwiftUI
import ThingsRemindersCore

private final class QuickEntryPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

private struct FloatingQuickEntryContainer: View {
    @Bindable var sessionState: AppState
    let hotkeyHint: String?
    let onDismiss: () -> Void

    var body: some View {
        Group {
            if sessionState.authState == .fullAccess {
                QuickEntrySheet(
                    state: sessionState,
                    defaultToInbox: true,
                    hotkeyHint: hotkeyHint,
                    onDismiss: onDismiss
                )
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ThingsTheme.accentBlue)
                        Text("需要提醒事项访问权限")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                    }
                    Text("请在授予 Apple 提醒事项完全访问权限后使用全局快速录入。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    if let err = sessionState.errorMessage, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Spacer()
                        Button("关闭", action: onDismiss)
                            .keyboardShortcut(.cancelAction)
                        Button("请求提醒事项权限") {
                            Task { await sessionState.requestAuthorizationAndLoad() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ThingsTheme.accentBlue)
                    }
                }
                .padding(22)
                .frame(width: 420)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(ThingsTheme.accentBlue)
    }
}

@MainActor
final class GlobalQuickEntryController: NSObject, NSWindowDelegate {
    private let store: RemindersStoreProtocol
    private let bridge: SharedAppBridge
    private var hotKeyManager: GlobalHotKeyManager?
    private var panel: QuickEntryPanel?
    private var previousFrontmostApp: NSRunningApplication?
    private var launchObserverToken: NSObjectProtocol?
    private var persistTask: Task<Void, Never>?
    private var panelSessionGeneration: UInt64 = 0
    private var isStarted: Bool = false

    init(store: RemindersStoreProtocol, bridge: SharedAppBridge) {
        self.store = store
        self.bridge = bridge
        super.init()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        hotKeyManager = GlobalHotKeyManager { [weak self] in
            self?.togglePanel()
        }
        bridge.onGlobalQuickEntryHotkeyChanged = { [weak self] hotkey in
            self?.applyHotkey(hotkey)
        }
        bridge.onPersistGlobalQuickEntryHotkey = { [weak self] hotkey in
            self?.persistHotkey(hotkey)
        }
        bridge.onRequestGlobalQuickEntry = { [weak self] in
            self?.showPanel()
        }
        applyHotkey(bridge.globalQuickEntryHotkey)

        launchObserverToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.store.authorizationState() == .fullAccess,
                      !self.bridge.hasLoadedSnapshot,
                      self.bridge.activeWindowIDs.isEmpty else { return }
                await self.loadPersistedConfigIfNeeded()
            }
        }
    }

    private func loadPersistedConfigIfNeeded() async {
        do {
            let fetched = try await store.fetchAllReminders()
            let partitioned = AppConfigCodec.partition(fetched)
            RemindersAppConfigStore.applyFetchedConfig(partitioned.configReminder, to: bridge)
        } catch {
            // Leave the default shortcut active if background read fails.
        }
    }

    private func persistHotkey(_ hotkey: GlobalQuickEntryHotkey) {
        let store = self.store
        let bridge = self.bridge
        let prior = persistTask
        persistTask = Task { @MainActor in
            await prior?.value
            await RemindersAppConfigStore.saveGlobalQuickEntryHotkey(hotkey, store: store, bridge: bridge)
        }
    }

    func applyHotkey(_ hotkey: GlobalQuickEntryHotkey) {
        let ok = hotKeyManager?.register(hotkey) ?? false
        bridge.globalQuickEntryRegistrationError = ok
            ? nil
            : "全局快捷键 \(hotkey.displayShortcut) 注册失败，可能已被其他应用占用"
    }

    func togglePanel() {
        if let panel, panel.isVisible, panel.alphaValue > 0.01, panel.isKeyWindow {
            dismissPanel(restorePreviousApp: true)
        } else {
            showPanel()
        }
    }

    func showPanel() {
        panelSessionGeneration &+= 1
        let openGeneration = panelSessionGeneration
        let isCurrentlyVisible = (panel?.isVisible == true && (panel?.alphaValue ?? 0) > 0.01)
        let wasAppInactive = !NSApp.isActive

        if !isCurrentlyVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousFrontmostApp = (front?.processIdentifier != ProcessInfo.processInfo.processIdentifier) ? front : nil
        }

        let sessionState = AppState(
            store: store,
            initialDestination: .smart(.inbox),
            bridge: bridge
        )
        if sessionState.authState == .fullAccess && !bridge.hasLoadedSnapshot {
            Task { await sessionState.bootstrap() }
        }

        let activeHotkeyHint = bridge.globalQuickEntryHotkey.isEnabled
            ? bridge.globalQuickEntryHotkey.displayShortcut
            : nil
        let rootView = FloatingQuickEntryContainer(
            sessionState: sessionState,
            hotkeyHint: activeHotkeyHint,
            onDismiss: { [weak self] in
                self?.dismissPanel(restorePreviousApp: true)
            }
        )

        let targetPanel: QuickEntryPanel
        if let existing = panel {
            targetPanel = existing
        } else {
            let created = QuickEntryPanel(
                contentRect: NSRect(x: 0, y: 0, width: 490, height: 340),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.titleVisibility = .hidden
            created.titlebarAppearsTransparent = true
            created.isFloatingPanel = true
            created.level = .floating
            created.hidesOnDeactivate = false
            created.isMovableByWindowBackground = true
            created.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
            created.standardWindowButton(.miniaturizeButton)?.isHidden = true
            created.standardWindowButton(.zoomButton)?.isHidden = true
            created.isReleasedWhenClosed = false
            created.delegate = self
            created.onEscape = { [weak self] in
                self?.dismissPanel(restorePreviousApp: true)
            }
            panel = created
            targetPanel = created
        }

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let width = max(490, fitting.width)
        let height = max(320, fitting.height)
        targetPanel.contentView = hostingView
        targetPanel.setContentSize(NSSize(width: width, height: height))

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        if let visibleFrame = screen?.visibleFrame {
            let originX = visibleFrame.midX - width / 2
            let originY = visibleFrame.minY + visibleFrame.height * 0.62 - height / 2
            let clampedY = max(visibleFrame.minY + 24, min(originY, visibleFrame.maxY - height - 24))
            targetPanel.setFrameOrigin(NSPoint(x: originX, y: clampedY))
        } else {
            targetPanel.center()
        }

        targetPanel.alphaValue = 1
        targetPanel.ignoresMouseEvents = false

        if wasAppInactive {
            let sameSpaceMainWindows = NSApp.windows.filter {
                $0 !== targetPanel && $0.isVisible && !$0.isMiniaturized && $0.level == .normal && $0.isOnActiveSpace
            }
            for window in sameSpaceMainWindows {
                window.orderOut(nil)
            }
            targetPanel.orderFrontRegardless()
            targetPanel.makeKeyAndOrderFront(nil)
            targetPanel.makeMain()
            NSRunningApplication.current.activate(options: [])
            DispatchQueue.main.async { [weak self, weak targetPanel] in
                guard let self, let targetPanel, self.panelSessionGeneration == openGeneration else { return }
                targetPanel.makeKeyAndOrderFront(nil)
                targetPanel.makeMain()
                for window in sameSpaceMainWindows.reversed() {
                    window.orderBack(nil)
                }
            }
        } else {
            targetPanel.orderFrontRegardless()
            targetPanel.makeKeyAndOrderFront(nil)
        }
    }

    func dismissPanel(restorePreviousApp: Bool) {
        panelSessionGeneration &+= 1
        let dismissGeneration = panelSessionGeneration
        panel?.contentView = nil
        let prev = previousFrontmostApp
        previousFrontmostApp = nil
        if restorePreviousApp, let prev, !prev.isTerminated {
            panel?.alphaValue = 0
            panel?.ignoresMouseEvents = true
            NSApp.yieldActivation(to: prev)
            prev.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, self.panelSessionGeneration == dismissGeneration else { return }
                self.panel?.orderOut(nil)
                self.panel?.alphaValue = 1
                self.panel?.ignoresMouseEvents = false
            }
        } else {
            panel?.orderOut(nil)
            panel?.alphaValue = 1
            panel?.ignoresMouseEvents = false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismissPanel(restorePreviousApp: true)
        return false
    }

    func windowWillClose(_ notification: Notification) {
        dismissPanel(restorePreviousApp: true)
    }
}
