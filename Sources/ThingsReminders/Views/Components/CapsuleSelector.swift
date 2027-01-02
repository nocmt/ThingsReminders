import SwiftUI

struct CapsuleSelector<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    var height: CGFloat = 38
    var icon: ((Value) -> String)?
    let title: (Value) -> String
    @Namespace private var namespace
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = selection == option
                Button {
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
                    .background {
                        if selected {
                            Capsule()
                                .fill(scheme == .dark ? Color.white.opacity(0.17) : ThingsTheme.cardBackground)
                                .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: height)
        .background(Color.secondary.opacity(0.11), in: Capsule())
        .animation(reduceMotion ? nil : ThingsMotion.selection, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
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
