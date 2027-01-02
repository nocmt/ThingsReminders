import AppKit
import SwiftUI

extension View {
    func dismissOnOutsideClick(when enabled: Bool = true) -> some View {
        modifier(OutsideDismissal(enabled: enabled))
    }
}

private struct OutsideDismissal: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let enabled: Bool

    func body(content: Content) -> some View {
        content.background(SheetClickMonitor(enabled: enabled, close: { dismiss() }))
    }
}

private struct SheetClickMonitor: NSViewRepresentable {
    let enabled: Bool
    let close: () -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.close = enabled ? close : nil
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stop()
    }

    final class MonitorView: NSView {
        var close: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let close = self.close, let sheet = self.window,
                      let parent = sheet.sheetParent, parent.attachedSheet === sheet,
                      sheet.attachedSheet == nil, sheet.isKeyWindow,
                      let target = event.window, target === parent || target === sheet else { return event }
                let point = target.convertPoint(toScreen: event.locationInWindow)
                guard !sheet.frame.contains(point),
                      parent.contentLayoutRect.contains(parent.convertPoint(fromScreen: point)) else { return event }
                close()
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
