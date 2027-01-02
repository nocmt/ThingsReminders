import SwiftUI
import ThingsRemindersCore

@MainActor
struct AISettingsView: View {
    @Binding var configuration: AIConfiguration
    @State private var status = ""
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(ThingsTheme.accentBlue)
                    .frame(width: 38, height: 38)
                    .background(ThingsTheme.accentBlue.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text("启用 AI 助手").font(.system(size: 15, weight: .semibold))
                    Text("创建和整理任务时，先预览，确认后再写入。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("启用 AI 助手", isOn: $configuration.enabled)
                    .toggleStyle(.switch).labelsHidden()
            }
            .padding(.horizontal, 4)

            SettingsGroup("服务配置") {
                field("API Key") {
                    SecureField("输入 API Key", text: $configuration.apiKey)
                }
                Divider()
                field("接口地址") {
                    TextField(AIConfiguration.defaultBaseURL, text: $configuration.baseURL)
                }
                Divider()
                field("模型") {
                    TextField(AIConfiguration.defaultModel, text: $configuration.model)
                }
            }
            HStack {
                Label("密钥保存在本机钥匙串中", systemImage: "lock")
                    .foregroundStyle(.secondary)
                Spacer()
                Link(destination: URL(string: "https://platform.deepseek.com/api_keys")!) {
                    HStack(spacing: 4) {
                        Text("获取 DeepSeek 密钥")
                        Image(systemName: "arrow.up.right").font(.caption)
                    }
                }
                .buttonStyle(.plain).foregroundStyle(ThingsTheme.accentBlue)
            }
            .padding(.horizontal, 4).font(.callout)
            HStack {
                if !status.isEmpty {
                    Text(status).font(.callout)
                        .foregroundStyle(failed ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("保存设置") { save() }
                    .buttonStyle(AccentActionStyle())
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
        .onChange(of: configuration) { _, _ in
            if !status.isEmpty { status = "" }
        }
    }

    private func field<Content: View>(_ name: String, @ViewBuilder input: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 13.5, weight: .medium)).frame(width: 72, alignment: .leading)
            input()
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .accessibilityLabel(name)
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(ThingsTheme.sidebarBackground, in: RoundedRectangle(cornerRadius: 9))
        }
        .frame(height: 56)
    }

    private func save() {
        do {
            var updated = configuration
            updated.baseURL = updated.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.model = AIConfiguration.storedModel(updated.model, baseURL: updated.baseURL)
            try AIConfigurationStore.shared.save(updated)
            configuration = updated
            failed = false
            Task { @MainActor in status = "已保存" }
        } catch {
            failed = true
            status = error.localizedDescription
        }
    }
}
