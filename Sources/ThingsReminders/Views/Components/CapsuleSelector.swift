import SwiftUI

struct CapsuleSelector<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    var height: CGFloat = 38
    var icon: ((Value) -> String)?
    let title: (Value) -> String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { bounds in
            let width = bounds.size.width / CGFloat(max(1, options.count))
            ZStack(alignment: .leading) {
                // One persistent thumb can retarget an in-flight slide without replacing a button background.
                if let index = options.firstIndex(of: selection) {
                    Capsule()
                        .fill(scheme == .dark ? Color.white.opacity(0.17) : ThingsTheme.cardBackground)
                        .frame(width: width)
                        .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
                        .offset(x: CGFloat(index) * width)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: index)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    ForEach(options, id: \.self) { option in
                        segment(option)
                            .frame(width: width)
                    }
                }
            }
        }
        .padding(3)
        .frame(height: height)
        .background(Color.secondary.opacity(0.11), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segment(_ option: Value) -> some View {
        let selected = selection == option
        return Button {
            selection = option
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon(option))
                        .foregroundStyle(selected ? ThingsTheme.accentBlue : Color.secondary)
                }
                Text(title(option)).lineLimit(1)
            }
            .font(.system(size: height < 32 ? 12 : 13.5, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(option))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AccentActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 17)
            .frame(minHeight: 34)
            .background(ThingsTheme.accentBlue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.44)
            .contentShape(Rectangle())
    }
}
