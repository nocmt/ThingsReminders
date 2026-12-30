import Foundation

public struct CardPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct CardRect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(_ point: CardPoint) -> Bool {
        guard width > 0, height > 0 else { return false }
        return point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}

public struct PendingOutsideClick: Equatable, Sendable {
    public let expandedReminderID: String
    public let downPoint: CardPoint

    public init(expandedReminderID: String, downPoint: CardPoint) {
        self.expandedReminderID = expandedReminderID
        self.downPoint = downPoint
    }
}

public enum ExpandedCardOutsideClickPolicy {
    public static let maxClickMovement: Double = 6.0

    public static func evaluateMouseDown(
        expandedReminderID: String?,
        pointInWindow: CardPoint,
        cardRectInWindow: CardRect?,
        isOverlayOrPopoverActive: Bool,
        isInContentView: Bool,
        isHitOnScroller: Bool
    ) -> PendingOutsideClick? {
        guard let expandedReminderID else { return nil }
        guard !isOverlayOrPopoverActive, isInContentView, !isHitOnScroller else { return nil }
        if let cardRectInWindow, cardRectInWindow.contains(pointInWindow) {
            return nil
        }
        return PendingOutsideClick(
            expandedReminderID: expandedReminderID,
            downPoint: pointInWindow
        )
    }

    public static func shouldDismissOnMouseUp(
        pending: PendingOutsideClick?,
        currentExpandedReminderID: String?,
        upPointInWindow: CardPoint,
        cardRectInWindow: CardRect?,
        isOverlayOrPopoverActive: Bool
    ) -> Bool {
        guard let pending else { return false }
        guard currentExpandedReminderID == pending.expandedReminderID else { return false }
        guard !isOverlayOrPopoverActive else { return false }
        if let cardRectInWindow, cardRectInWindow.contains(upPointInWindow) {
            return false
        }
        let dx = upPointInWindow.x - pending.downPoint.x
        let dy = upPointInWindow.y - pending.downPoint.y
        return (dx * dx + dy * dy) <= (maxClickMovement * maxClickMovement)
    }
}
