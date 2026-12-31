import SwiftUI
import ThingsRemindersCore

struct ThingsCheckbox: View {
    let isCompleted: Bool
    var isDashed: Bool = false
    var priority: TaskPriority = .none
    var accentColor: Color = ThingsTheme.accentBlue
    var size: CGFloat = 16
    var action: () -> Void

    @State private var isHovered = false

    private var strokeColor: Color {
        if isCompleted {
            return accentColor
        }
        switch priority {
        case .high: return ThingsTheme.overdueRed.opacity(0.85)
        case .medium: return .orange
        case .low: return ThingsTheme.accentBlue
        case .none: break
        }
        if isHovered {
            return accentColor.opacity(0.85)
        }
        return Color.secondary.opacity(0.48)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isCompleted {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(accentColor)
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.62, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(isHovered ? accentColor.opacity(0.08) : Color.clear)
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(
                            strokeColor,
                            style: StrokeStyle(
                                lineWidth: priority == .high ? 1.6 : 1.35,
                                lineCap: .round,
                                dash: isDashed ? [2.6, 2.2] : []
                            )
                        )
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle().inset(by: -4))
            .scaleEffect(isCompleted ? 1.0 : (isHovered ? 1.05 : 1.0))
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isCompleted)
            .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(isCompleted ? "标记为未完成" : "标记为已完成")
    }
}

struct MiniChecklistCheckbox: View {
    let isCompleted: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(
                        isCompleted ? ThingsTheme.accentBlue : Color.secondary.opacity(0.45),
                        lineWidth: 1.25
                    )
                    .frame(width: 13, height: 13)
                if isCompleted {
                    Circle()
                        .fill(ThingsTheme.accentBlue)
                        .frame(width: 13, height: 13)
                    Image(systemName: "checkmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
