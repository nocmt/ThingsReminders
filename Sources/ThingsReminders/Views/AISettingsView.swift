import SwiftUI
import ThingsRemindersCore

@MainActor
struct AISettingsView: View {
    @State private var configuration: AIConfiguration
    @State private var status = ""
    @State private var failed = false

    init() {
        _configuration = State(initialValue: AIConfigurationStore.shared.load())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("AI 助手")
                    .font(.system(size: 20, weight: .semibold))
                Text("使用 DeepSeek 将自然语言整理成待办任务和子任务。生成结果会先预览，确认后才写入提醒事项。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle("启用 AI 助手", isOn: $configuration.enabled)

            VStack(alignment: .leading, spacing: 6) {
                Text("DeepSeek API Key").font(.system(size: 12.5, weight: .medium))
                SecureField("sk-...", text: $configuration.apiKey)
                    .textFieldStyle(.roundedBorder)
                Text("API Key 保存在本机 macOS 钥匙串中，不会写入偏好文件。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Base URL").font(.system(size: 12.5, weight: .medium))
                TextField("https://api.deepseek.com", text: $configuration.baseURL)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("模型").font(.system(size: 12.5, weight: .medium))
                TextField(AIConfiguration.defaultModel, text: $configuration.model)
                    .textFieldStyle(.roundedBorder)
                Text("DeepSeek 默认模型为 deepseek-flash。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Link("前往 DeepSeek 开放平台", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                .font(.system(size: 12.5, weight: .medium))

            Divider()

            HStack {
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: 12.5))
                        .foregroundStyle(failed ? Color.red : Color.secondary)
                }
                Spacer()
                Button("保存") { save() }
                    .buttonStyle(.borderedProminent)
                    .tint(ThingsTheme.accentBlue)
            }
        }
        .padding(24)
        .frame(width: 500)
    }

    private func save() {
        do {
            try AIConfigurationStore.shared.save(configuration)
            failed = false
            status = "已保存"
        } catch {
            failed = true
            status = error.localizedDescription
        }
    }
}
