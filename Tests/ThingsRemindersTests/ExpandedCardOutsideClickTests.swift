import Testing
@testable import ThingsRemindersCore

@Suite("ExpandedCardOutsideClickPolicy Tests")
struct ExpandedCardOutsideClickTests {
    private let card = CardRect(x: 260, y: 300, width: 520, height: 180)

    @Test("Click outside card dismisses expanded card")
    func clickOutsideDismisses() {
        let down = CardPoint(x: 120, y: 200)
        let up = CardPoint(x: 122, y: 203)
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: down,
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(pending != nil)
        #expect(
            ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: up,
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
    }

    @Test("Click inside card does not dismiss")
    func clickInsideDoesNotDismiss() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 320, y: 360),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(pending == nil)
    }

    @Test("Text-selection drag starting inside and releasing outside does not dismiss")
    func dragFromInsideToOutsideDoesNotDismiss() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 300, y: 380),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(pending == nil)
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: CardPoint(x: 100, y: 380),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
    }

    @Test("Drag outside card exceeding movement threshold does not dismiss")
    func dragOutsideDoesNotDismiss() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 100, y: 200),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: CardPoint(x: 107, y: 200),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
    }

    @Test("Mouse down outside and mouse up inside does not dismiss")
    func downOutsideUpInsideDoesNotDismiss() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 258, y: 350),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: CardPoint(x: 262, y: 350),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
    }

    @Test("Overlay, popover, scroller, or titlebar chrome prevents dismissal")
    func overlaysPopoversScrollersAndChromeBlockDismissal() {
        #expect(
            ExpandedCardOutsideClickPolicy.evaluateMouseDown(
                expandedReminderID: "task-1",
                pointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: true,
                isInContentView: true,
                isHitOnScroller: false
            ) == nil
        )
        #expect(
            ExpandedCardOutsideClickPolicy.evaluateMouseDown(
                expandedReminderID: "task-1",
                pointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false,
                isInContentView: false,
                isHitOnScroller: false
            ) == nil
        )
        #expect(
            ExpandedCardOutsideClickPolicy.evaluateMouseDown(
                expandedReminderID: "task-1",
                pointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false,
                isInContentView: true,
                isHitOnScroller: true
            ) == nil
        )

        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 80, y: 80),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: true
            )
        )
    }

    @Test("Changed or cleared expanded ID between down and up skips dismissal")
    func changedExpandedIDSkipsDismissal() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 80, y: 80),
            cardRectInWindow: card,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: nil,
                upPointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
        #expect(
            !ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-2",
                upPointInWindow: CardPoint(x: 80, y: 80),
                cardRectInWindow: card,
                isOverlayOrPopoverActive: false
            )
        )
    }

    @Test("Offscreen expanded card with nil rect dismisses on click inside content view")
    func offscreenCardDismissesOnClick() {
        let pending = ExpandedCardOutsideClickPolicy.evaluateMouseDown(
            expandedReminderID: "task-1",
            pointInWindow: CardPoint(x: 400, y: 200),
            cardRectInWindow: nil,
            isOverlayOrPopoverActive: false,
            isInContentView: true,
            isHitOnScroller: false
        )
        #expect(
            ExpandedCardOutsideClickPolicy.shouldDismissOnMouseUp(
                pending: pending,
                currentExpandedReminderID: "task-1",
                upPointInWindow: CardPoint(x: 401, y: 201),
                cardRectInWindow: nil,
                isOverlayOrPopoverActive: false
            )
        )
    }
}
