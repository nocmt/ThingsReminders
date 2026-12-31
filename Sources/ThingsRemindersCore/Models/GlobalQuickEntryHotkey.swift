import Foundation

public struct GlobalHotkeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let control = GlobalHotkeyModifiers(rawValue: 1 << 0)
    public static let option = GlobalHotkeyModifiers(rawValue: 1 << 1)
    public static let shift = GlobalHotkeyModifiers(rawValue: 1 << 2)
    public static let command = GlobalHotkeyModifiers(rawValue: 1 << 3)
}

public enum GlobalHotkeyKey: Hashable, Sendable {
    case space
}

public enum GlobalQuickEntryHotkey: String, Codable, CaseIterable, Identifiable, Sendable {
    case controlOptionSpace
    case optionSpace
    case controlSpace
    case commandShiftSpace
    case optionShiftSpace
    case disabled

    public var id: String { rawValue }
    public var isEnabled: Bool { self != .disabled }

    public var key: GlobalHotkeyKey? {
        switch self {
        case .disabled: return nil
        default: return .space
        }
    }

    public var modifiers: GlobalHotkeyModifiers {
        switch self {
        case .controlOptionSpace: return [.control, .option]
        case .optionSpace: return [.option]
        case .controlSpace: return [.control]
        case .commandShiftSpace: return [.command, .shift]
        case .optionShiftSpace: return [.option, .shift]
        case .disabled: return []
        }
    }

    public var displayShortcut: String {
        switch self {
        case .controlOptionSpace: return "⌃⌥ Space"
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .commandShiftSpace: return "⇧⌘ Space"
        case .optionShiftSpace: return "⇧⌥ Space"
        case .disabled: return "已停用"
        }
    }

    public var menuTitle: String {
        switch self {
        case .controlOptionSpace: return "⌃⌥ Space（默认）"
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space（注意输入法冲突）"
        case .commandShiftSpace: return "⇧⌘ Space"
        case .optionShiftSpace: return "⇧⌥ Space"
        case .disabled: return "停用全局快捷键"
        }
    }
}
