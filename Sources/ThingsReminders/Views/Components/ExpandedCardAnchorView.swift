import AppKit
import SwiftUI
import ThingsRemindersCore

@MainActor
final class ExpandedCardAnchorRegistry {
    static let shared = ExpandedCardAnchorRegistry()

    private struct Entry {
        let reminderID: String
        weak var view: NSView?
        var commitAndCollapse: @MainActor () -> Void
    }

    private var entries: [ObjectIdentifier: Entry] = [:]

    private init() {}

    func register(
        view: NSView,
        in window: NSWindow,
        reminderID: String,
        commitAndCollapse: @escaping @MainActor () -> Void
    ) {
        entries[ObjectIdentifier(window)] = Entry(
            reminderID: reminderID,
            view: view,
            commitAndCollapse: commitAndCollapse
        )
    }

    func unregister(view: NSView, in window: NSWindow?) {
        if let window {
            let key = ObjectIdentifier(window)
            if let existing = entries[key], existing.view === view || existing.view == nil {
                entries.removeValue(forKey: key)
            }
            return
        }
        entries = entries.filter { _, entry in
            entry.view != nil && entry.view !== view
        }
    }

    func cardRectInWindow(for window: NSWindow, reminderID: String) -> CardRect? {
        let key = ObjectIdentifier(window)
        guard let entry = entries[key],
              entry.reminderID == reminderID,
              let view = entry.view,
              view.window === window,
              !view.isHiddenOrHasHiddenAncestor,
              view.bounds.width > 0,
              view.bounds.height > 0 else {
            return nil
        }
        let rect = view.convert(view.bounds, to: nil)
        return CardRect(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    @discardableResult
    func commitAndCollapse(for window: NSWindow, reminderID: String) -> Bool {
        let key = ObjectIdentifier(window)
        guard let entry = entries[key],
              entry.reminderID == reminderID,
              entry.view != nil else {
            return false
        }
        entry.commitAndCollapse()
        return true
    }
}

final class ExpandedCardMarkerNSView: NSView {
    var reminderID: String = ""
    var onCommitAndCollapse: (@MainActor () -> Void)?
    private weak var registeredWindow: NSWindow?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let previousWindow = registeredWindow
        if let previousWindow, previousWindow !== window {
            ExpandedCardAnchorRegistry.shared.unregister(view: self, in: previousWindow)
            registeredWindow = nil
        }
        syncRegistration()
    }

    func syncRegistration() {
        guard let window else {
            ExpandedCardAnchorRegistry.shared.unregister(view: self, in: registeredWindow)
            registeredWindow = nil
            return
        }
        guard !reminderID.isEmpty, let onCommitAndCollapse else { return }
        registeredWindow = window
        ExpandedCardAnchorRegistry.shared.register(
            view: self,
            in: window,
            reminderID: reminderID,
            commitAndCollapse: onCommitAndCollapse
        )
    }

    func unregister() {
        ExpandedCardAnchorRegistry.shared.unregister(view: self, in: registeredWindow)
        registeredWindow = nil
    }
}

struct ExpandedCardAnchorView: NSViewRepresentable {
    let reminderID: String
    let onCommitAndCollapse: @MainActor () -> Void

    func makeNSView(context: Context) -> ExpandedCardMarkerNSView {
        let view = ExpandedCardMarkerNSView()
        view.reminderID = reminderID
        view.onCommitAndCollapse = onCommitAndCollapse
        return view
    }

    func updateNSView(_ nsView: ExpandedCardMarkerNSView, context: Context) {
        nsView.reminderID = reminderID
        nsView.onCommitAndCollapse = onCommitAndCollapse
        nsView.syncRegistration()
    }

    static func dismantleNSView(_ nsView: ExpandedCardMarkerNSView, coordinator: ()) {
        nsView.unregister()
    }
}
