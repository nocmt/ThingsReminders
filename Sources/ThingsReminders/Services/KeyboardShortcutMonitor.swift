import AppKit
import Foundation
import ThingsRemindersCore

/// Handles Things 3 keyboard shortcuts that SwiftUI `.commands` cannot safely bind
/// without interfering with text inputs (`Space`, `Return`, Numpad Enter, `Delete`,
/// `⌘Delete`, arrows, `⌘C/V/A/Z`, `⇧⌘Z`, `⌥⌘↑/↓`, `⌃[` / `⌃]`, `⌃⌥⌘↑↓`,
/// `⌃Space` / `⌥Space`, `⌘Return`, `⇧⌘C`, Calendar `←/→` & `⇧←/→`,
/// type-anywhere Quick Find, and Markdown formatting in multi-line note editors).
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
        guard let state, state.authState == .fullAccess else { return event }
        guard let hostWindow, let eventWindow = event.window else { return event }

        let isMainWindow = (eventWindow === hostWindow && hostWindow.isKeyWindow)
        let isSheetOfHost = (eventWindow.sheetParent === hostWindow && eventWindow.isKeyWindow)
        guard isMainWindow || isSheetOfHost else { return event }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = (event.charactersIgnoringModifiers ?? "").lowercased()
        let keyCode = event.keyCode
        let isReturnKey = (keyCode == 36 || keyCode == 76)

        let firstResponder = eventWindow.firstResponder
        let textView = firstResponder as? NSTextView
        let isEditingText = textView != nil
        let isMultilineEditor = (textView != nil) && !(textView!.isFieldEditor)
        let isFocusedControl = (firstResponder is NSDatePicker) || (firstResponder is NSPopUpButton)

        // Allow Markdown formatting in multi-line note editors even inside sheets (e.g. QuickEntrySheet).
        if isMultilineEditor, let tv = textView, !tv.hasMarkedText() {
            if handleMarkdownShortcut(tv: tv, chars: chars, mods: mods, keyCode: keyCode) {
                return nil
            }
        }

        // Block all other global shortcuts while any sheet or overlay/popover is open.
        guard isMainWindow, hostWindow.sheets.isEmpty else { return event }
        if state.isAnyOverlayOrSheetPresented {
            return event
        }

        // Shortcuts active while editing text inside an expanded card.
        if isEditingText {
            if isReturnKey && mods == [.command] && state.expandedReminderID != nil {
                guard !(textView?.hasMarkedText() ?? false) else { return event }
                state.saveAndCloseExpandedCard()
                return nil
            }
            if chars == "c" && mods == [.command, .shift] && state.expandedReminderID != nil {
                guard !(textView?.hasMarkedText() ?? false) else { return event }
                state.requestAddChecklistItemToSelected()
                return nil
            }
            if chars == "c" && mods == [.command, .option] && state.expandedReminderID != nil {
                guard !(textView?.hasMarkedText() ?? false) else { return event }
                state.requestAddSubtaskToSelected()
                return nil
            }
            return event
        }

        // Do not steal keys from focused non-text controls (e.g. date pickers, pop-up buttons).
        if isFocusedControl {
            return event
        }

        // Non-editing global shortcuts inside the main window.
        // 1. Escape / Ctrl+Escape
        if keyCode == 53 {
            if mods == [.control] {
                state.clearTagFilter()
                return nil
            }
            if mods.isEmpty {
                if state.expandedReminderID != nil {
                    state.expandedReminderID = nil
                    return nil
                }
                if state.selectedTagFilter != nil {
                    state.clearTagFilter()
                    return nil
                }
                if !state.activeSelectedIDs.isEmpty {
                    state.clearSelection()
                    return nil
                }
            }
            return event
        }

        // 2. Ctrl+Space or Opt+Space -> Quick Entry
        if keyCode == 49 && (mods == [.control] || mods == [.option]) {
            state.isQuickEntryPresented = true
            return nil
        }

        // 3. Space -> New to-do in current context
        if keyCode == 49 && mods.isEmpty {
            Task { await state.createNewTaskInCurrentContext() }
            return nil
        }

        // 4. Return / Numpad Enter -> Expand selected item (or save if expanded)
        if isReturnKey {
            if mods == [.command] && state.expandedReminderID != nil {
                state.saveAndCloseExpandedCard()
                return nil
            }
            if mods.isEmpty, let id = state.selectedReminderID {
                state.expandedReminderID = id
                return nil
            }
            return event
        }

        // 5. Shift+Cmd+C -> Add checklist item; Opt+Cmd+C -> Add sub-to-do to selected
        if chars == "c" && mods == [.command, .shift] {
            if state.selectedReminderID != nil || !state.activeSelectedIDs.isEmpty {
                state.requestAddChecklistItemToSelected()
                return nil
            }
        }
        if chars == "c" && mods == [.command, .option] {
            if state.selectedReminderID != nil || !state.activeSelectedIDs.isEmpty {
                state.requestAddSubtaskToSelected()
                return nil
            }
        }

        // 6. Backspace / Forward delete / Cmd+Delete -> Delete selected item(s)
        if (keyCode == 51 || keyCode == 117) && (mods.isEmpty || mods == [.command]) {
            if !state.activeSelectedIDs.isEmpty {
                Task { await state.deleteSelected() }
                return nil
            }
        }

        // 7. Up / Down arrows (navigation, multi-select, reorder, sidebar cycle)
        if keyCode == 126 || keyCode == 125 {
            let delta = keyCode == 126 ? -1 : 1
            if mods.isEmpty {
                state.navigateSelection(delta: delta)
                return nil
            }
            if mods == [.option] {
                if keyCode == 126 { state.selectFirst() } else { state.selectLast() }
                return nil
            }
            if mods == [.shift] {
                state.extendSelection(delta: delta)
                return nil
            }
            if mods == [.option, .shift] {
                state.extendSelectionToEdge(top: keyCode == 126)
                return nil
            }
            if mods == [.option, .command] {
                state.moveSelectedOrder(delta: delta)
                return nil
            }
            if mods == [.control, .option, .command] {
                state.navigateSidebar(delta: delta)
                return nil
            }
        }

        // 7b. Calendar Left / Right arrows (prev/next day, Shift for prev/next month)
        if state.selectedDestination == .smart(.calendar), (keyCode == 123 || keyCode == 124) {
            let delta = keyCode == 123 ? -1 : 1
            let cal = CalendarGridHelper.mondayFirstCalendar()
            if mods.isEmpty {
                if let next = cal.date(byAdding: .day, value: delta, to: state.calendarSelectedDate) {
                    state.calendarSelectedDate = cal.startOfDay(for: next)
                    state.clearSelection()
                    return nil
                }
            } else if mods == [.shift] {
                if let next = cal.date(byAdding: .month, value: delta, to: state.calendarSelectedDate) {
                    state.calendarSelectedDate = cal.startOfDay(for: next)
                    state.clearSelection()
                    return nil
                }
            }
        }

        // 8. Date shifting: Ctrl+] / Ctrl+[ (±1d), Ctrl+Shift+] / Ctrl+Shift+[ (±7d)
        if keyCode == 30 || chars == "]" || chars == "}" {
            if mods == [.control] {
                Task { await state.shiftSelectedDueDate(days: 1) }
                return nil
            }
            if mods == [.control, .shift] {
                Task { await state.shiftSelectedDueDate(days: 7) }
                return nil
            }
        }
        if keyCode == 33 || chars == "[" || chars == "{" {
            if mods == [.control] {
                Task { await state.shiftSelectedDueDate(days: -1) }
                return nil
            }
            if mods == [.control, .shift] {
                Task { await state.shiftSelectedDueDate(days: -7) }
                return nil
            }
        }

        // 9. Selection, clipboard & undo/redo commands when NOT editing text
        if mods == [.command] {
            switch chars {
            case "a":
                state.selectAllVisible()
                return nil
            case "c":
                if let text = state.copySelectedSummary() {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    return nil
                }
            case "v":
                if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                    Task { await state.createTasksFromClipboardText(text) }
                    return nil
                }
            case "z":
                if state.canUndo {
                    Task { await state.undo() }
                    return nil
                }
            default:
                break
            }
        }
        if mods == [.command, .shift] && chars == "z" {
            if state.canRedo {
                Task { await state.redo() }
                return nil
            }
        }

        // 10. Opt+Cmd+V -> Move copied item(s) here
        if mods == [.option, .command] && chars == "v" {
            if !state.copiedReminderIDs.isEmpty {
                Task { await state.moveCopiedHere() }
                return nil
            }
        }

        // 11. Type-anywhere Quick Find (accepts single or multi-char committed strings; skips dead-keys/IME pre-edit)
        if (mods.isEmpty || mods == [.shift]),
           !event.isARepeat,
           !((firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false),
           let raw = event.characters,
           isTypeToSearchText(raw) {
            state.quickFindInitialQuery = raw
            state.isQuickFindPresented = true
            return nil
        }

        return event
    }

    private func isTypeToSearchText(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        var hasValidSearchScalar = false
        for scalar in text.unicodeScalars {
            // Exclude control chars, whitespace, and macOS function key Private Use Area (0xF700–0xF8FF).
            if CharacterSet.controlCharacters.contains(scalar) { return false }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return false }
            if (0xF700...0xF8FF).contains(scalar.value) { return false }
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "#" {
                hasValidSearchScalar = true
            }
        }
        return hasValidSearchScalar
    }

    // MARK: - Markdown Notes Formatting

    private func handleMarkdownShortcut(
        tv: NSTextView,
        chars: String,
        mods: NSEvent.ModifierFlags,
        keyCode: UInt16
    ) -> Bool {
        // Wrap selection
        if mods == [.command] && chars == "b" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "**", suffix: "**")
            }
        }
        if mods == [.command] && chars == "i" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "*", suffix: "*")
            }
        }
        if mods == [.command, .shift] && chars == "u" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "::", suffix: "::")
            }
        }
        if mods == [.command, .option] && chars == "u" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "~~", suffix: "~~")
            }
        }
        if mods == [.command, .shift] && chars == "j" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "`", suffix: "`")
            }
        }
        if mods == [.command, .shift] && chars == "k" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.wrapSelection(text: $0, selectedRange: $1, prefix: "[", suffix: "](https://)")
            }
        }

        // Line prefixing
        if mods == [.command] && (chars == "'" || keyCode == 39) {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.toggleLinePrefix(text: $0, selectedRange: $1, prefix: "> ")
            }
        }
        if mods == [.command, .shift] && chars == "l" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.toggleLinePrefix(text: $0, selectedRange: $1, prefix: "- ")
            }
        }
        if mods == [.command, .control] && chars == "l" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.toggleLinePrefix(text: $0, selectedRange: $1, prefix: "- [ ] ")
            }
        }
        if mods == [.command, .control] && chars == "1" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.toggleLinePrefix(text: $0, selectedRange: $1, prefix: "# ")
            }
        }
        if mods == [.command, .control] && chars == "2" {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.toggleLinePrefix(text: $0, selectedRange: $1, prefix: "## ")
            }
        }

        // Indent / Outdent
        if mods == [.command] && (keyCode == 30 || chars == "]") {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.indentLines(text: $0, selectedRange: $1, indent: "  ")
            }
        }
        if mods == [.command] && (keyCode == 33 || chars == "[") {
            return applyMarkdownTransform(to: tv) {
                MarkdownFormatter.outdentLines(text: $0, selectedRange: $1, indent: "  ")
            }
        }

        return false
    }

    private func applyMarkdownTransform(
        to tv: NSTextView,
        transform: (String, NSRange) -> (text: String, selectedRange: NSRange)
    ) -> Bool {
        let original = tv.string
        let selectedRange = tv.selectedRange()
        let (updated, newSelection) = transform(original, selectedRange)
        if updated == original {
            tv.setSelectedRange(newSelection)
            return true
        }
        let fullRange = NSRange(location: 0, length: (original as NSString).length)
        guard tv.shouldChangeText(in: fullRange, replacementString: updated) else { return false }
        tv.textStorage?.replaceCharacters(in: fullRange, with: updated)
        tv.didChangeText()
        tv.setSelectedRange(newSelection)
        return true
    }
}
