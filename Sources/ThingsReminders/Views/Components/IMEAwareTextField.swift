import AppKit
import SwiftUI

final class FocusableNSTextField: NSTextField {
    var onMultilinePaste: ((String) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "v", currentEditor() != nil,
           let onMultilinePaste, stringValue.isEmpty,
           let text = NSPasteboard.general.string(forType: .string),
           text.split(whereSeparator: \.isNewline).count > 1 {
            onMultilinePaste(text)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    var shouldAutoFocus = false
    var shouldSelectAllOnFocus = false
    var shouldSuppressAutoFocus = false
    private var didScheduleFocus = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attemptAutoFocusIfNeeded()
    }

    func attemptAutoFocusIfNeeded() {
        guard shouldAutoFocus, !shouldSuppressAutoFocus, isEditable, !didScheduleFocus, window != nil else { return }
        didScheduleFocus = true
        let selectAll = shouldSelectAllOnFocus
        for delay in [0.0, 0.08, 0.22] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self,
                      let win = self.window,
                      self.shouldAutoFocus,
                      !self.shouldSuppressAutoFocus,
                      self.isEditable else { return }
                let responder = win.firstResponder
                let canTakeFocus = responder == nil || responder === win || responder === self
                guard canTakeFocus, responder !== self.currentEditor() else { return }
                win.makeFirstResponder(self)
                if let editor = self.currentEditor() as? NSTextView {
                    if selectAll {
                        editor.selectAll(nil)
                    } else {
                        let end = (self.stringValue as NSString).length
                        editor.setSelectedRange(NSRange(location: end, length: 0))
                    }
                }
            }
        }
    }
}

/// Native AppKit single-line text field that guards against macOS Chinese/CJK IME
/// pre-edit `markedText` feedback loops, preventing duplicated characters during
/// Pinyin/Wubi composition and SwiftUI re-renders.
struct IMEAwareTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var font: NSFont
    var textColor: NSColor = .labelColor
    var isBordered: Bool = false
    var isEnabled: Bool = true
    var autoFocus: Bool = false
    var selectAllOnFocus: Bool = false
    var suppressAutoFocus: Bool = false
    var onMultilinePaste: ((String) -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    var onMoveUp: (() -> Void)? = nil
    var onMoveDown: (() -> Void)? = nil
    var onEndEditing: (() -> Void)? = nil
    var onDeleteBackwardWhenEmpty: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> FocusableNSTextField {
        let textField = FocusableNSTextField()
        textField.onMultilinePaste = onMultilinePaste
        textField.isEditable = isEnabled
        textField.isSelectable = true
        if isBordered {
            textField.isBordered = true
            textField.isBezeled = true
            textField.bezelStyle = .roundedBezel
            textField.drawsBackground = true
            textField.focusRingType = .default
        } else {
            textField.isBordered = false
            textField.isBezeled = false
            textField.drawsBackground = false
            textField.focusRingType = .none
        }
        textField.font = font
        textField.textColor = textColor
        textField.placeholderString = placeholder
        textField.stringValue = text
        textField.lineBreakMode = .byTruncatingTail
        textField.cell?.usesSingleLineMode = true
        textField.cell?.isScrollable = true
        textField.cell?.wraps = false
        textField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField.setContentHuggingPriority(.required, for: .vertical)
        textField.setContentCompressionResistancePriority(.required, for: .vertical)
        textField.shouldAutoFocus = autoFocus
        textField.shouldSelectAllOnFocus = selectAllOnFocus
        textField.shouldSuppressAutoFocus = suppressAutoFocus
        textField.delegate = context.coordinator
        context.coordinator.lastSyncedText = text
        return textField
    }

    func updateNSView(_ nsView: FocusableNSTextField, context: Context) {
        context.coordinator.parent = self
        nsView.placeholderString = placeholder
        nsView.font = font
        nsView.textColor = textColor
        nsView.onMultilinePaste = onMultilinePaste
        nsView.isEditable = isEnabled
        nsView.shouldAutoFocus = autoFocus
        nsView.shouldSelectAllOnFocus = selectAllOnFocus
        nsView.shouldSuppressAutoFocus = suppressAutoFocus

        if nsView.currentEditor() == nil && nsView.stringValue != text {
            nsView.stringValue = text
            context.coordinator.lastSyncedText = text
        } else {
            let hasMarkedText = (nsView.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
            if !hasMarkedText && nsView.stringValue != text && text != context.coordinator.lastSyncedText {
                nsView.stringValue = text
                context.coordinator.lastSyncedText = text
            }
        }

        nsView.attemptAutoFocusIfNeeded()
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: IMEAwareTextField
        var lastSyncedText: String = ""

        init(parent: IMEAwareTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let textField = notification.object as? NSTextField else { return }
            if let fieldEditor = textField.currentEditor() as? NSTextView, fieldEditor.hasMarkedText() {
                return
            }
            let value = textField.stringValue
            lastSyncedText = value
            if parent.text != value {
                parent.text = value
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let textField = notification.object as? NSTextField else { return }
            let value = textField.stringValue
            lastSyncedText = value
            if parent.text != value {
                parent.text = value
            }
            parent.onEndEditing?()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }

            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if let onSubmit = parent.onSubmit {
                    let value = control.stringValue
                    lastSyncedText = value
                    if parent.text != value {
                        parent.text = value
                    }
                    onSubmit()
                    return true
                }
                return false
            }

            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if let onCancel = parent.onCancel {
                    onCancel()
                    return true
                }
                return false
            }

            if commandSelector == #selector(NSResponder.deleteBackward(_:)),
               control.stringValue.isEmpty,
               let onDeleteBackwardWhenEmpty = parent.onDeleteBackwardWhenEmpty {
                onDeleteBackwardWhenEmpty()
                return true
            }

            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                if let onMoveUp = parent.onMoveUp {
                    onMoveUp()
                    return true
                }
                return false
            }

            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                if let onMoveDown = parent.onMoveDown {
                    onMoveDown()
                    return true
                }
                return false
            }

            return false
        }
    }
}
