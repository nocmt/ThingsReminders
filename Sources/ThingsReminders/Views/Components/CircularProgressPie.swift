import SwiftUI

private func clampedProgressPercentage(completed: Int, total: Int) -> Int {
    guard total > 0, completed > 0 else { return 0 }
    if completed >= total { return 100 }
    let raw = Int(((Double(completed) / Double(total)) * 100.0).rounded())
    return min(99, max(1, raw))
}

struct CircularProgressPie: View {
    let completed: Int
    let total: Int
    let color: Color
    var size: CGFloat = 15
    var isDecorative: Bool = false
    var isDashed: Bool = false

    var progress: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completed) / Double(total)))
    }

    var percentage: Int {
        clampedProgressPercentage(completed: completed, total: total)
    }

    private var isComplete: Bool {
        total > 0 && completed >= total
    }

    private var effectiveColor: Color {
        isComplete ? ThingsTheme.logbookGreen : color
    }

    private var tooltipText: String {
        total > 0 ? "完成度 \(percentage)%（\(completed)/\(total)）" : "暂无任务"
    }

    private var accessibilityText: String {
        guard total > 0 else { return "暂无任务" }
        if isComplete {
            return "已完成，\(completed)/\(total)"
        }
        return "完成度 \(percentage)%，已完成 \(completed)/\(total)"
    }

    var body: some View {
        let pie = ZStack {
            if isComplete {
                Circle()
                    .fill(effectiveColor)
                Image(systemName: "checkmark")
                    .font(.system(size: max(6.5, size * 0.52), weight: .bold))
                    .foregroundStyle(.white)
            } else {
                if isDashed {
                    Circle()
                        .stroke(
                            color.opacity(total == 0 ? 0.62 : 0.78),
                            style: StrokeStyle(lineWidth: max(1.3, size * 0.095), dash: [2.5, 2.2])
                        )
                } else {
                    Circle()
                        .stroke(color.opacity(total == 0 ? 0.62 : 0.78), lineWidth: max(1.3, size * 0.095))
                }

                if progress > 0 {
                    PieSlice(progress: progress)
                        .fill(color)
                        .padding(max(2.0, size * 0.14))
                }
            }
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.25), value: progress)

        if isDecorative {
            pie
                .accessibilityHidden(true)
        } else {
            pie
                .help(tooltipText)
                .accessibilityLabel(accessibilityText)
        }
    }
}

struct ProjectProgressBadge: View {
    enum Style {
        case compact
        case fraction
        case card
        case header
    }

    let completed: Int
    let total: Int
    let color: Color
    var style: Style = .compact

    private var progress: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completed) / Double(total)))
    }

    private var percentage: Int {
        clampedProgressPercentage(completed: completed, total: total)
    }

    private var isComplete: Bool {
        total > 0 && completed >= total
    }

    private var effectiveColor: Color {
        isComplete ? ThingsTheme.logbookGreen : color
    }

    private var accessibilityText: String {
        guard total > 0 else { return "清单暂无任务" }
        if isComplete {
            return "清单已完成，\(completed)/\(total)"
        }
        return "清单完成度 \(percentage)%，已完成 \(completed)/\(total)"
    }

    var body: some View {
        switch style {
        case .compact:
            if total > 0 {
                Text("\(percentage)%")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(effectiveColor.opacity(0.18)))
                    .overlay(Capsule().stroke(effectiveColor.opacity(0.35), lineWidth: 0.5))
                    .help("已完成 \(completed)/\(total)（\(percentage)%）")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText)
            }

        case .fraction:
            if total > 0 {
                Text("\(completed)/\(total)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(isComplete ? ThingsTheme.logbookGreen : .secondary)
                    .help("已完成 \(completed)/\(total)（\(percentage)%）")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText)
            }

        case .card:
            HStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(effectiveColor.opacity(0.20))
                        Capsule()
                            .fill(effectiveColor)
                            .frame(width: max(0, geo.size.width * progress))
                    }
                }
                .frame(width: 42, height: 5)

                Text("\(percentage)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(total > 0 ? .primary : .secondary)
                    .frame(minWidth: 30, alignment: .trailing)

                if total > 0 {
                    Text("\(completed)/\(total)")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .help(total > 0 ? "已完成 \(completed)/\(total)（\(percentage)%）" : "暂无任务")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)

        case .header:
            HStack(spacing: 6) {
                if isComplete {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(effectiveColor)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(effectiveColor.opacity(0.22))
                            Capsule()
                                .fill(effectiveColor)
                                .frame(width: max(0, geo.size.width * progress))
                        }
                    }
                    .frame(width: 34, height: 5)
                }

                Text(total > 0 ? "\(percentage)% · \(completed)/\(total)" : "0%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(total > 0 ? .primary : .secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(effectiveColor.opacity(total > 0 ? 0.16 : 0.10)))
            .overlay(Capsule().stroke(effectiveColor.opacity(total > 0 ? 0.30 : 0.18), lineWidth: 0.5))
            .help(total > 0 ? "清单完成度 \(percentage)%（已完成 \(completed)/\(total)）" : "清单暂无任务")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
        }
    }
}

private struct PieSlice: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let startAngle = Angle(degrees: -90)
        let endAngle = Angle(degrees: -90 + 360 * progress)
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        path.closeSubpath()
        return path
    }
}
