import Foundation

public enum SmartList: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case inbox
    case all
    case today
    case week
    case upcoming
    case anytime
    case someday
    case trash
    case tagged
    case calendar
    case matrix
    case focus
    case logbook
    case abandoned

    public var id: String { rawValue }

    /// Keep the legacy identifier for stored destinations and imports.
    public static let navigationItems = allCases.filter { $0 != .inbox && $0 != .someday && $0 != .tagged }

    public var title: String {
        switch self {
        case .inbox: return "收件箱"
        case .all: return "所有"
        case .week: return "最近7天"
        case .today: return "今天"
        case .upcoming: return "计划"
        case .matrix: return "四象限"
        case .focus: return "番茄专注"
        case .calendar: return "日历"
        case .anytime: return "随时"
        case .tagged: return "标签"
        case .trash: return "垃圾桶"
        case .someday: return "某天"
        case .logbook: return "已完成"
        case .abandoned: return "已放弃"
        }
    }

    public var systemImage: String {
        switch self {
        case .inbox: return "tray.fill"
        case .all: return "tray.full.fill"
        case .week: return "calendar.badge.clock"
        case .today: return "calendar"
        case .upcoming: return "calendar"
        case .matrix: return "square.grid.2x2.fill"
        case .focus: return "timer"
        case .calendar: return "calendar.day.timeline.left"
        case .anytime: return "square.stack.3d.up.fill"
        case .tagged: return "tag"
        case .trash: return "trash"
        case .someday: return "archivebox.fill"
        case .logbook: return "checkmark.square"
        case .abandoned: return "xmark.square"
        }
    }

    public var accentColorHex: String {
        switch self {
        case .inbox: return "#2D8CFF"
        case .all: return "#4C74F5"
        case .week: return "#4C74F5"
        case .today: return "#F5B700"
        case .upcoming: return "#EB4D3D"
        case .matrix: return "#5075EB"
        case .focus: return "#5B6CFF"
        case .calendar: return "#5856D6"
        case .anytime: return "#2BA89E"
        case .tagged: return "#4C74F5"
        case .trash: return "#888C96"
        case .someday: return "#B59E6B"
        case .logbook: return "#34A853"
        case .abandoned: return "#8E8E93"
        }
    }

    public var emptyMessage: String {
        switch self {
        case .inbox: return "收件箱已清空"
        case .all: return "没有待办事项"
        case .week: return "最近7天没有安排"
        case .today: return "今天没有待办事项"
        case .upcoming: return "未来暂无计划事项"
        case .matrix: return "暂无待办事项"
        case .focus: return "还没有专注记录"
        case .calendar: return "这一天暂无待办安排"
        case .anytime: return "暂无可随时处理的事项"
        case .tagged: return "暂无匹配的任务"
        case .trash: return "垃圾桶为空"
        case .someday: return "暂无标记为“某天”的事项"
        case .logbook: return "还没有已完成的事项"
        case .abandoned: return "没有已放弃的事项"
        }
    }
}

public enum SidebarDestination: Hashable, Identifiable, Codable, Sendable {
    case smart(SmartList)
    case area(String)
    case project(String)

    public var id: String {
        switch self {
        case .smart(let smart): return "smart:\(smart.rawValue)"
        case .area(let areaID): return "area:\(areaID)"
        case .project(let projectID): return "project:\(projectID)"
        }
    }
}

/// Wraps a `SidebarDestination` with a unique per-request `UUID` so macOS SwiftUI
/// `WindowGroup(id:for:)` never deduplicates "新建窗口" / "在新窗口中打开" into an existing window.
public struct WindowOpenRequest: Hashable, Codable, Sendable {
    public let windowID: UUID
    public let destination: SidebarDestination

    public init(destination: SidebarDestination = .smart(.today), windowID: UUID = UUID()) {
        self.windowID = windowID
        self.destination = destination
    }
}

/// A write destination, independent of the smart view and its date and tag filters.
public enum TaskLocation: Hashable, Sendable {
    case unfiled
    case list(String)
    case group(String)

    public init(destination: SidebarDestination) {
        switch destination {
        case .area(let name): self = .list(name)
        case .project(let id): self = .group(id)
        case .smart: self = .unfiled
        }
    }
}
