import AppKit
import SwiftUI
import ThingsRemindersCore

struct PermissionView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(ThingsTheme.accentBlue.opacity(0.12))
                    .frame(width: 72, height: 72)
                Image(systemName: state.authState == .notDetermined ? "checklist" : "lock.shield")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(ThingsTheme.accentBlue)
            }

            VStack(spacing: 8) {
                Text(titleText)
                    .font(.system(size: 20, weight: .semibold))
                Text(descriptionText)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            if let errorMessage = state.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(ThingsTheme.overdueRed)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.overdueRed.opacity(0.08)))
            }

            HStack(spacing: 12) {
                if state.authState == .notDetermined {
                    Button {
                        Task { await state.requestAuthorizationAndLoad() }
                    } label: {
                        Text("授权访问提醒事项")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ThingsTheme.accentBlue)
                } else {
                    Button("打开系统设置") {
                        openRemindersPrivacySettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ThingsTheme.accentBlue)

                    Button("重新检测权限") {
                        Task { await state.bootstrap() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, 4)

            Text("数据仅保存在您的 Apple 提醒事项中，不建立独立数据库，也不上传到任何第三方服务器。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThingsTheme.canvasBackground)
    }

    private var titleText: String {
        switch state.authState {
        case .notDetermined: return "连接 Apple 提醒事项"
        case .denied: return "尚未授予提醒事项权限"
        case .restricted: return "提醒事项访问受系统限制"
        case .fullAccess: return "已连接 Apple 提醒事项"
        }
    }

    private var descriptionText: String {
        switch state.authState {
        case .notDetermined:
            return "以 Things 3 风格浏览收件箱、今天、计划、随时、某天与日志簿，所有修改实时双向同步到 Apple 提醒事项。"
        case .denied:
            return "请在“系统设置 > 隐私与安全性 > 提醒事项”中允许 ThingsReminders 访问您的提醒事项，然后点击重新检测。"
        case .restricted:
            return "当前账户的家长控制或设备管理策略限制了对提醒事项的访问。"
        case .fullAccess:
            return "已准备就绪。"
        }
    }

    private func openRemindersPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }
}
