import SwiftUI
import ThingsRemindersCore

enum PreferencesSection: String, CaseIterable {
    case tasks = "任务"
    case ai = "AI 助手"

    static let key = "preferences.section"
    static func selectAI() { UserDefaults.standard.set(Self.ai.rawValue, forKey: key) }
}

struct PreferencesView: View {
    let bridge: SharedAppBridge
    @AppStorage(PreferencesSection.key) private var section = PreferencesSection.tasks
    @State var draft: AIConfiguration?

    var body: some View {
        VStack(spacing: 22) {
            CapsuleSelector(label: "设置分类", selection: $section, options: PreferencesSection.allCases,
                            height: 40, icon: { $0 == .ai ? "sparkles" : "checkmark.circle" },
                            title: \.rawValue)
                .frame(width: 276)
            // Keep the selector and the window stationary during tab changes and the first keychain load.
            VStack {
                switch section {
                case .tasks:
                    TaskDefaultsView(bridge: bridge)
                case .ai:
                    if let binding = Binding($draft) {
                        AISettingsView(configuration: binding)
                    } else {
                        ProgressView().controlSize(.small)
                            .onAppear { draft = AIConfigurationStore.shared.load() }
                    }
                }
            }
            .frame(minHeight: 336, alignment: .top)
        }
        .padding(24)
        .frame(width: 520, alignment: .top)
        .background(ThingsTheme.sidebarBackground)
        .tint(ThingsTheme.accentBlue)
        .navigationTitle("设置")
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary).padding(.leading, 4)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 16)
                .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(ThingsTheme.hairline))
        }
    }
}
