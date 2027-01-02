import AppKit
import Foundation
import ThingsRemindersCore

/// Only intercept task keys when the list owns focus. Menu shortcuts live in AppCommands.
@MainActor
final class KeyboardShortcutMonitor {
    nonisolated(unsafe) private var monitor: Any?
    nonisolated(unsafe) private var mouseMonitor: Any?
    private var pendingOutsideClick: PendingOutsideClick?
    private weak var state: AppState?
    private weak var hostWindow: NSWindow?

    init(state: AppState) {
        self.state = state
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
    }

    func start(for window: NSWindow) {
        hostWindow = window
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
        }
        if mouseMonitor == nil {
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                guard let self else { return event }
                return self.handleMouse(event)
            }
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        pendingOutsideClick = nil
        hostWindow = nil
    }

    private func handleMouse(_ event: NSEvent) -> NSEvent? {
        guard let state, state.authState == .fullAccess else {
            pendingOutsideClick = nil
            return event
        }
        guard let hostWindow, event.window === hostWindow else {
            return event
        }

        let location = event.locationInWindow
        let point = CardPoint(x: Double(location.x), y: Double(location.y))

        switch event.type {
        case .leftMouseDown:
            let expandedID = state.expandedReminderID
            let cardRect = expandedID.flatMap {
                ExpandedCardAnchorRegistry.shared.cardRectInWindow(for: hostWindow, reminderID: $0)
            }
            pendingOutsideClick = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
                expandedReminderID: expandedID,
                pointInWindow: point,
                cardRectInWindow: cardRect,
                isOverlayOrPopoverActive: isOverlayOrPopoverActive(in: hostWindow, state: state),
                isInContentView: isInContentView(window: hostWindow, point: location),
                isHitOnScroller: isHitOnScroller(in: hostWindow, point: location)
            )
        case .leftMouseUp:
            let pending = pendingOutsideClick
            pendingOutsideClick = nil
            guard let pending else { return event }
            let cardRect = ExpandedCardAnchorRegistry.shared.cardRectInWindow(
                for: hostWindow,
                reminderID: pending.expandedReminderID
            )
            let shouldDismiss = ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: state.expandedReminderID,
                upPointInWindow: point,
                cardRectInWindow: cardRect,
                isOverlayOrPopoverActive: isOverlayOrPopoverActive(in: hostWindow, state: state)
            )
            if shouldDismiss {
                DispatchQueue.main.async { [weak self] in
                    guard let self,
                          let state = self.state,
                          let hostWindow = self.hostWindow,
                          state.expandedReminderID == pending.expandedReminderID,
                          !self.isOverlayOrPopoverActive(in: hostWindow, state: state) else {
                        return
                    }
                    let handled = ExpandedCardAnchorRegistry.shared.commitAndCollapse(
                        for: hostWindow,
                        reminderID: pending.expandedReminderID
                    )
                    if !handled {
                        state.saveAndCloseExpandedCard()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak state] in
                            if state?.expandedReminderID == pending.expandedReminderID {
                                state?.expandedReminderID = nil
                            }
                        }
                    }
                }
            }
        default:
            break
        }

        return event
    }

    private func isOverlayOrPopoverActive(in window: NSWindow, state: AppState) -> Bool {
        if state.isAnyOverlayOrSheetPresented || !window.sheets.isEmpty {
            return true
        }
        return window.childWindows?.contains(where: { child in
            child.isVisible && String(describing: type(of: child)).localizedCaseInsensitiveContains("popover")
        }) ?? false
    }

    private func isInContentView(window: NSWindow, point: NSPoint) -> Bool {
        guard let contentView = window.contentView else { return false }
        let local = contentView.convert(point, from: nil)
        return contentView.bounds.contains(local) && contentView.hitTest(point) != nil
    }

    private func isHitOnScroller(in window: NSWindow, point: NSPoint) -> Bool {
        guard let contentView = window.contentView,
              var current = contentView.hitTest(point) else {
            return false
        }
        while current !== contentView {
            if current is NSScroller {
                return true
            }
            guard let parent = current.superview else { break }
            current = parent
        }
        return false
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let state, state.authState == .fullAccess,
              let window = hostWindow, event.window === window, window.isKeyWindow,
              !isOverlayOrPopoverActive(in: window, state: state) else { return event }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let responder = window.firstResponder
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if (responder as? NSTextInputClient)?.hasMarkedText() == true { return event }
        if isReturn, mods == .command, state.expandedReminderID != nil {
            state.saveAndCloseExpandedCard()
            return nil
        }
        if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "v",
           let editor = responder as? NSTextView, editor.string.isEmpty,
           editor.isFieldEditor,
           let field = (editor.delegate as AnyObject?) as? FocusableNSTextField,
           field.currentEditor() === editor, let paste = field.onMultilinePaste,
           let text = NSPasteboard.general.string(forType: .string),
           text.split(whereSeparator: \.isNewline).count > 1 {
            paste(text)
            return nil
        }
        guard !(responder is NSTextView || responder is NSControl) else { return event }

        if mods.isEmpty {
            switch event.keyCode {
            case 53: // Escape
                if state.expandedReminderID != nil {
                    state.expandedReminderID = nil
                } else if state.selectedTagFilter != nil {
                    state.clearTagFilter()
                } else if !state.activeSelectedIDs.isEmpty {
                    state.clearSelection()
                } else {
                    return event
                }
            case 36, 76: // Return or keypad Enter
                guard let id = state.selectedReminderID else { return event }
                state.expandedReminderID = id
            case 51, 117: // Backspace or forward delete
                guard !event.isARepeat, !state.activeSelectedIDs.isEmpty else { return event }
                Task { await state.deleteSelected() }
            case 125, 126:
                state.navigateSelection(delta: event.keyCode == 126 ? -1 : 1)
            case 123, 124:
                guard state.selectedDestination == .smart(.calendar) else { return event }
                let calendar = CalendarGridHelper.mondayFirstCalendar()
                let days = event.keyCode == 123 ? -1 : 1
                if let date = calendar.date(byAdding: .day, value: days, to: state.calendarSelectedDate) {
                    state.calendarSelectedDate = calendar.startOfDay(for: date)
                    state.clearSelection()
                }
            default:
                return event
            }
            return nil
        }

        if mods == .shift, event.keyCode == 125 || event.keyCode == 126 {
            state.extendSelection(delta: event.keyCode == 126 ? -1 : 1)
            return nil
        }

        // Keep standard clipboard operations, leaving native text editing and undo to AppKit.
        guard mods == .command else { return event }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a":
            state.selectAllVisible()
        case "c":
            guard let text = state.copySelectedSummary() else { return event }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "v":
            guard !event.isARepeat, state.selectedDestination != .smart(.trash) else { return event }
            if state.activeSelectedIDs.count == 1,
               let selectedID = state.selectedReminderID,
               let item = state.reminder(for: selectedID),
               state.list(for: item.listID)?.allowsContentModifications == true,
               TaskAttachmentClipboard.containsScreenshot {
                do {
                    try TaskAttachmentClipboard.pasteScreenshot(to: item.stableLinkID)
                    state.errorMessage = nil
                } catch {
                    state.errorMessage = error.localizedDescription
                }
                return nil
            }
            guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return event }
            let paste = TaskPaste(text, location: state.entryLocation, contextDay: state.pasteContext())
            if paste.rows.count > 1 { state.taskPaste = paste }
            else { Task { await state.createTasksFromClipboardText(text) } }
        default:
            return event
        }
        return nil
    }
}
