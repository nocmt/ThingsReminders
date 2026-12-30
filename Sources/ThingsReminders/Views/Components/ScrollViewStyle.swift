import AppKit
import SwiftUI

enum AppScrollBarStyle: Equatable {
    case hidden
    case slimOverlay
}

final class HiddenOverlayScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        0
    }

    override func draw(_ dirtyRect: NSRect) {}
    override func drawKnob() {}
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

final class SlimOverlayScroller: NSScroller {
    private var isPointerHovering = false
    private var trackingAreaRef: NSTrackingArea?

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isPointerHovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isPointerHovering = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        let knobRect = rect(for: .knob)
        guard knobRect.width > 0 && knobRect.height > 0 else { return }
        let isVertical = bounds.height >= bounds.width
        let thickness: CGFloat = isPointerHovering ? 6.5 : 4.5
        let pillRect: NSRect
        if isVertical {
            let h = max(24, knobRect.height - 4)
            let clampedH = min(h, knobRect.height)
            pillRect = NSRect(
                x: knobRect.maxX - thickness - 3,
                y: knobRect.minY + (knobRect.height - clampedH) / 2,
                width: thickness,
                height: clampedH
            )
        } else {
            let w = max(24, knobRect.width - 4)
            let clampedW = min(w, knobRect.width)
            pillRect = NSRect(
                x: knobRect.minX + (knobRect.width - clampedW) / 2,
                y: knobRect.maxY - thickness - 3,
                width: clampedW,
                height: thickness
            )
        }
        let path = NSBezierPath(roundedRect: pillRect, xRadius: thickness / 2, yRadius: thickness / 2)
        NSColor.labelColor.withAlphaComponent(isPointerHovering ? 0.36 : 0.22).setFill()
        path.fill()
    }
}

private final class ScrollViewStyleAnchorView: NSView {
    var style: AppScrollBarStyle = .slimOverlay
    private weak var configuredScrollView: NSScrollView?
    private var appliedStyle: AppScrollBarStyle?
    nonisolated(unsafe) private var styleObserver: NSObjectProtocol?
    private var didScheduleDeferredApply = false

    deinit {
        if let styleObserver {
            NotificationCenter.default.removeObserver(styleObserver)
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        configuredScrollView = nil
        appliedStyle = nil
        installObserverIfNeeded()
        applyStyleIfNeeded()
        scheduleDeferredApply()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configuredScrollView = nil
        appliedStyle = nil
        installObserverIfNeeded()
        applyStyleIfNeeded()
        scheduleDeferredApply()
    }

    override func layout() {
        super.layout()
        applyStyleIfNeeded(allowTile: false)
    }

    private func installObserverIfNeeded() {
        guard styleObserver == nil else { return }
        styleObserver = NotificationCenter.default.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.configuredScrollView = nil
                self.appliedStyle = nil
                self.applyStyleIfNeeded()
            }
        }
    }

    private func scheduleDeferredApply() {
        guard !didScheduleDeferredApply else { return }
        didScheduleDeferredApply = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.didScheduleDeferredApply = false
            self.applyStyleIfNeeded()
        }
    }

    func applyStyleIfNeeded(allowTile: Bool = true) {
        guard let scrollView = enclosingScrollView else { return }
        if configuredScrollView === scrollView
            && appliedStyle == style
            && scrollView.scrollerStyle == .overlay
            && scrollView.autohidesScrollers {
            return
        }
        var needsTile = false

        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
            needsTile = true
        }
        if !scrollView.autohidesScrollers {
            scrollView.autohidesScrollers = true
            needsTile = true
        }

        switch style {
        case .hidden:
            if !(scrollView.verticalScroller is HiddenOverlayScroller) {
                let scroller = HiddenOverlayScroller()
                scroller.scrollerStyle = .overlay
                scrollView.verticalScroller = scroller
                needsTile = true
            }
            if !(scrollView.horizontalScroller is HiddenOverlayScroller) {
                let scroller = HiddenOverlayScroller()
                scroller.scrollerStyle = .overlay
                scrollView.horizontalScroller = scroller
                needsTile = true
            }
            if scrollView.hasHorizontalScroller {
                scrollView.hasHorizontalScroller = false
                needsTile = true
            }
            let targetInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
            if scrollView.scrollerInsets.top != targetInsets.top
                || scrollView.scrollerInsets.left != targetInsets.left
                || scrollView.scrollerInsets.bottom != targetInsets.bottom
                || scrollView.scrollerInsets.right != targetInsets.right {
                scrollView.scrollerInsets = targetInsets
                needsTile = true
            }

        case .slimOverlay:
            if !(scrollView.verticalScroller is SlimOverlayScroller) {
                let scroller = SlimOverlayScroller()
                scroller.scrollerStyle = .overlay
                scrollView.verticalScroller = scroller
                needsTile = true
            }
            if !(scrollView.horizontalScroller is SlimOverlayScroller) {
                let scroller = SlimOverlayScroller()
                scroller.scrollerStyle = .overlay
                scrollView.horizontalScroller = scroller
                needsTile = true
            }
            let targetInsets = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 2)
            if scrollView.scrollerInsets.top != targetInsets.top
                || scrollView.scrollerInsets.left != targetInsets.left
                || scrollView.scrollerInsets.bottom != targetInsets.bottom
                || scrollView.scrollerInsets.right != targetInsets.right {
                scrollView.scrollerInsets = targetInsets
                needsTile = true
            }
        }

        configuredScrollView = scrollView
        appliedStyle = style

        if needsTile {
            if allowTile {
                scrollView.tile()
            } else {
                DispatchQueue.main.async { [weak scrollView] in
                    scrollView?.tile()
                }
            }
        }
    }
}

private struct ScrollViewStyleConfigurator: NSViewRepresentable {
    let style: AppScrollBarStyle

    func makeNSView(context: Context) -> ScrollViewStyleAnchorView {
        let view = ScrollViewStyleAnchorView()
        view.style = style
        return view
    }

    func updateNSView(_ nsView: ScrollViewStyleAnchorView, context: Context) {
        if nsView.style != style {
            nsView.style = style
            nsView.applyStyleIfNeeded()
        } else {
            nsView.applyStyleIfNeeded(allowTile: false)
        }
    }
}

extension View {
    func appScrollBarStyle(_ style: AppScrollBarStyle) -> some View {
        background(
            ScrollViewStyleConfigurator(style: style)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
    }
}
