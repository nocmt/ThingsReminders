import AppKit
import Foundation
import SwiftUI
import ThingsRemindersCore

private final class UpdateCheckWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

@MainActor
final class AppUpdateController {
    private let bridge: SharedAppBridge
    private let service: AppUpdateService
    private let currentVersion: String
    private var isStarted: Bool = false
    private var startupCheckTask: Task<Void, Never>?
    private var activeCheckTask: Task<Void, Never>?
    private var updateWindow: UpdateCheckWindow?
    private var hasCenteredWindow: Bool = false

    init(
        bridge: SharedAppBridge,
        service: AppUpdateService = AppUpdateService(),
        currentVersion: String = AppUpdateController.readBundleVersion()
    ) {
        self.bridge = bridge
        self.service = service
        self.currentVersion = currentVersion
        self.bridge.currentAppVersion = currentVersion
    }

    nonisolated static func readBundleVersion() -> String {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "1.0.0"
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        bridge.currentAppVersion = currentVersion
        bridge.onCheckForUpdates = { [weak self] userInitiated in
            self?.triggerCheck(userInitiated: userInitiated)
        }
        bridge.onOpenUpdateWindow = { [weak self] in
            self?.presentUpdateWindow()
        }

        startupCheckTask?.cancel()
        startupCheckTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.bridge.updateState == .idle else { return }
            self.triggerCheck(userInitiated: false)
        }
    }

    func stop() {
        startupCheckTask?.cancel()
        startupCheckTask = nil
        activeCheckTask?.cancel()
        activeCheckTask = nil
        bridge.onCheckForUpdates = nil
        bridge.onOpenUpdateWindow = nil
        isStarted = false
    }

    func triggerCheck(userInitiated: Bool) {
        if userInitiated {
            bridge.dismissedUpdateBannerVersion = nil
            presentUpdateWindow()
        }

        guard !bridge.updateState.isChecking else { return }
        if userInitiated {
            bridge.updateState = .checking
        }

        let service = self.service
        let version = self.currentVersion

        activeCheckTask?.cancel()
        activeCheckTask = Task { @MainActor [weak self] in
            let result = await service.checkForUpdates(currentVersion: version)
            guard !Task.isCancelled, let self else { return }
            if !userInitiated, case .failed = result {
                self.bridge.updateState = .idle
            } else {
                self.bridge.updateState = result
            }
            self.activeCheckTask = nil
        }
    }

    func presentUpdateWindow() {
        let window = ensureWindow()
        if !hasCenteredWindow {
            window.center()
            hasCenteredWindow = true
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func ensureWindow() -> UpdateCheckWindow {
        if let updateWindow {
            return updateWindow
        }

        let window = UpdateCheckWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "软件更新"
        window.isReleasedWhenClosed = false
        window.titleVisibility = .visible
        window.tabbingMode = .disallowed
        window.animationBehavior = .utilityWindow

        let rootView = UpdateCheckView(
            bridge: bridge,
            onCheckNow: { [weak self] in
                self?.triggerCheck(userInitiated: true)
            },
            onClose: { [weak window] in
                window?.close()
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        window.contentViewController = hostingController
        self.updateWindow = window
        return window
    }
}
