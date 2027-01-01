import AppKit
import SwiftUI
import ThingsRemindersCore

struct MarkdownEditorCommand: Equatable {
    enum Action: Equatable {
        case bold
        case italic
        case highlight
        case heading(Int)
    }

    let id = UUID()
    let action: Action
}

fileprivate final class NotesNSTextView: NSTextView {
    var slashCommands = false
    var onChecklist: (() -> Void)?
    var onSubtask: (() -> Void)?
    var onTags: (() -> Void)?
    var onPasteImage: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let range = selectedRange()
        guard slashCommands, isEditable, !hasMarkedText(), event.characters == "/",
              event.modifierFlags.intersection([.control, .command, .option]).isEmpty,
              range.length == 0, range.location != NSNotFound,
              (string as NSString).lineRange(for: range).location == range.location else {
            super.keyDown(with: event)
            return
        }

        let menu = NSMenu()
        func add(_ title: String, _ icon: String, _ value: String) {
            let entry = menu.addItem(withTitle: title, action: #selector(useCommand(_:)), keyEquivalent: "")
            entry.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            entry.representedObject = value
            entry.target = self
        }
        add("一级标题", "1.square", "# ")
        add("二级标题", "2.square", "## ")
        add("三级标题", "3.square", "### ")
        menu.addItem(.separator())
        add("无序列表", "list.bullet", "- ")
        add("有序列表", "list.number", "1. ")
        if onChecklist != nil { add("检查项", "checkmark.square", "checklist") }
        add("引用", "quote.opening", "> ")
        add("水平分割线", "minus", "---\n")
        if onSubtask != nil || onTags != nil { menu.addItem(.separator()) }
        if onSubtask != nil { add("子任务", "list.bullet.indent", "subtask") }
        if onTags != nil { add("标签", "tag", "tags") }
        let rect = firstRect(forCharacterRange: range, actualRange: nil)
        if !menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.minY - 4), in: nil) {
            // A dismissed menu must still allow literal paths starting with "/".
            insertText("/", replacementRange: range)
        }
    }

    @objc private func useCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String else { return }
        switch command {
        case "checklist": onChecklist?()
        case "subtask": onSubtask?()
        case "tags": onTags?()
        default: insertText(command, replacementRange: selectedRange())
        }
    }

    override func paste(_ sender: Any?) {
        if let onPasteImage,
           let images = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil),
           !images.isEmpty {
            onPasteImage()
            return
        }
        // Always paste plain text so pasted URLs/Markdown keep consistent styling.
        pasteAsPlainText(sender)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard onPasteImage != nil,
              NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil) else {
            return menu
        }
        let item = NSMenuItem(
            title: "粘贴截图",
            action: #selector(paste(_:)),
            keyEquivalent: "v"
        )
        item.keyEquivalentModifierMask = [.command]
        item.image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)
        item.target = self
        if let index = menu.items.firstIndex(where: { $0.action == #selector(NSTextView.paste(_:)) }) {
            menu.removeItem(at: index)
            menu.insertItem(item, at: index)
        } else {
            menu.insertItem(item, at: 0)
            if menu.items.count > 1 {
                menu.insertItem(.separator(), at: 1)
            }
        }
        return menu
    }
}

struct LinkAwareNotesEditor: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont = .systemFont(ofSize: 12.5)
    var minHeight: CGFloat = 42
    var maxHeight: CGFloat = 140
    var slashCommands = false
    var onChecklist: (() -> Void)?
    var onSubtask: (() -> Void)?
    var onTags: (() -> Void)?
    var onPasteImage: (() -> Void)? = nil
    var onEndEditing: (() -> Void)?
    var formatCommand: MarkdownEditorCommand? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        let scroller = SlimOverlayScroller()
        scroller.scrollerStyle = .overlay
        scrollView.verticalScroller = scroller
        scrollView.scrollerInsets = NSEdgeInsets(top: 2, left: 0, bottom: 2, right: 0)

        let textView = NotesNSTextView()
        textView.isEditable = isEnabled
        textView.slashCommands = slashCommands
        textView.onPasteImage = onPasteImage
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.importsGraphics = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.drawsBackground = false
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 4
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = NSSize(width: 0, height: minHeight)
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(ThingsTheme.accentBlue),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        textView.delegate = context.coordinator
        textView.string = text
        context.coordinator.lastSyncedText = text
        context.coordinator.applyLinkHighlighting(to: textView)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NotesNSTextView else { return }
        textView.isEditable = isEnabled
        textView.onChecklist = onChecklist
        textView.onSubtask = onSubtask
        textView.onTags = onTags
        textView.onPasteImage = onPasteImage
        if textView.font != font {
            textView.font = font
        }
        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        if !textView.hasMarkedText() && textView.string != text && text != context.coordinator.lastSyncedText {
            textView.string = text
            context.coordinator.lastSyncedText = text
            context.coordinator.applyLinkHighlighting(to: textView)
            scrollView.invalidateIntrinsicContentSize()
        }
        if let formatCommand, formatCommand.id != context.coordinator.lastFormatCommandID {
            context.coordinator.lastFormatCommandID = formatCommand.id
            context.coordinator.apply(formatCommand.action, to: textView)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let textView = nsView.documentView as? NotesNSTextView,
              let textContainer = textView.textContainer,
              let layoutManager = textView.layoutManager else {
            return nil
        }
        let targetWidth = proposal.width ?? nsView.bounds.width
        if targetWidth > 1 {
            let contentWidth = max(1, targetWidth - textView.textContainerInset.width * 2)
            if abs(textContainer.containerSize.width - contentWidth) > 0.5 {
                textContainer.containerSize = NSSize(width: contentWidth, height: .greatestFiniteMagnitude)
            }
            layoutManager.ensureLayout(for: textContainer)
        }
        let usedHeight = ceil(layoutManager.usedRect(for: textContainer).height + textView.textContainerInset.height * 2 + 2)
        let clampedHeight = min(maxHeight, max(minHeight, usedHeight))
        context.coordinator.lastReportedHeight = clampedHeight
        return CGSize(width: targetWidth > 0 ? targetWidth : 200, height: clampedHeight)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LinkAwareNotesEditor
        var lastSyncedText: String = ""
        var lastAppliedLinks: [DetectedNoteLink] = []
        var lastReportedHeight: CGFloat = 0
        var lastFormatCommandID: UUID?

        init(parent: LinkAwareNotesEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NotesNSTextView else { return }
            if textView.hasMarkedText() {
                return
            }
            let updated = textView.string
            lastSyncedText = updated
            if parent.text != updated {
                parent.text = updated
            }
            applyLinkHighlighting(to: textView)
            if let textContainer = textView.textContainer,
               let layoutManager = textView.layoutManager {
                let usedHeight = ceil(layoutManager.usedRect(for: textContainer).height + textView.textContainerInset.height * 2 + 2)
                let clampedHeight = min(parent.maxHeight, max(parent.minHeight, usedHeight))
                if abs(clampedHeight - lastReportedHeight) > 0.5 {
                    lastReportedHeight = clampedHeight
                    textView.enclosingScrollView?.invalidateIntrinsicContentSize()
                }
            } else {
                textView.enclosingScrollView?.invalidateIntrinsicContentSize()
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            guard let textView = notification.object as? NotesNSTextView else { return }
            let updated = textView.string
            lastSyncedText = updated
            if parent.text != updated {
                parent.text = updated
            }
            applyLinkHighlighting(to: textView)
            parent.onEndEditing?()
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if NSEvent.modifierFlags.contains(.option) {
                textView.window?.makeFirstResponder(textView)
                let clamped = min(max(0, charIndex), (textView.string as NSString).length)
                textView.setSelectedRange(NSRange(location: clamped, length: 0))
                return true
            }
            let resolvedURL: URL?
            if let url = link as? URL {
                resolvedURL = url
            } else if let str = link as? String {
                resolvedURL = URL(string: str)
            } else {
                resolvedURL = nil
            }
            if let url = resolvedURL {
                NSWorkspace.shared.open(url)
                return true
            }
            return false
        }

        func applyLinkHighlighting(to textView: NSTextView) {
            guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
            let fullText = textView.string
            let fullRange = NSRange(location: 0, length: storage.length)
            let selectedRanges = textView.selectedRanges
            let links = NotesLinkDetector.detectLinks(in: fullText)
            if links.isEmpty && lastAppliedLinks.isEmpty {
                return
            }
            lastAppliedLinks = links

            storage.beginEditing()
            if fullRange.length > 0 {
                storage.removeAttribute(.link, range: fullRange)
                storage.removeAttribute(.underlineStyle, range: fullRange)
                storage.removeAttribute(.cursor, range: fullRange)
                storage.removeAttribute(.toolTip, range: fullRange)
                storage.addAttribute(.font, value: parent.font, range: fullRange)
                storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: fullRange)
            }
            for link in links {
                guard NSMaxRange(link.range) <= storage.length else { continue }
                storage.addAttributes([
                    .link: link.url,
                    .foregroundColor: NSColor(ThingsTheme.accentBlue),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .cursor: NSCursor.pointingHand,
                    .toolTip: "\(link.url.absoluteString)（点击打开，⌥点击编辑）",
                ], range: link.range)
            }
            storage.endEditing()

            textView.selectedRanges = selectedRanges
            textView.typingAttributes = [
                .font: parent.font,
                .foregroundColor: NSColor.labelColor,
            ]
        }

        fileprivate func apply(_ action: MarkdownEditorCommand.Action, to textView: NotesNSTextView) {
            let selected = textView.selectedRange()
            let original = textView.string
            let result: (text: String, selectedRange: NSRange)
            switch action {
            case .bold:
                result = MarkdownFormatter.wrapSelection(text: original, selectedRange: selected,
                                                           prefix: "**", suffix: "**")
            case .italic:
                result = MarkdownFormatter.wrapSelection(text: original, selectedRange: selected,
                                                           prefix: "*", suffix: "*")
            case .highlight:
                result = MarkdownFormatter.wrapSelection(text: original, selectedRange: selected,
                                                           prefix: "==", suffix: "==")
            case .heading(let level):
                let clampedLevel = min(3, max(1, level))
                result = MarkdownFormatter.toggleLinePrefix(
                    text: original,
                    selectedRange: selected,
                    prefix: String(repeating: "#", count: clampedLevel) + " "
                )
            }

            let fullRange = NSRange(location: 0, length: (original as NSString).length)
            guard textView.shouldChangeText(in: fullRange, replacementString: result.text) else { return }
            textView.textStorage?.replaceCharacters(in: fullRange, with: result.text)
            textView.didChangeText()
            textView.setSelectedRange(result.selectedRange)
            lastSyncedText = result.text
            if parent.text != result.text {
                parent.text = result.text
            }
            textView.window?.makeFirstResponder(textView)
        }
    }
}
