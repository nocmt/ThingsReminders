import AppKit
import SwiftUI
import ThingsRemindersCore

private final class NotesNSTextView: NSTextView {
    override func paste(_ sender: Any?) {
        // Always paste plain text so pasted URLs/Markdown keep consistent styling.
        pasteAsPlainText(sender)
    }
}

struct LinkAwareNotesEditor: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont = .systemFont(ofSize: 12.5)
    var minHeight: CGFloat = 42
    var maxHeight: CGFloat = 140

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
        textView.isEditable = true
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
    }
}
