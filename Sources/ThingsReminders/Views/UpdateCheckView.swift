import AppKit
import SwiftUI
import ThingsRemindersCore

struct UpdateCheckView: View {
    private static let checkedTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let releaseDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let byteCountFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter
    }()

    @Bindable var bridge: SharedAppBridge
    let onCheckNow: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Divider().opacity(0.6)

            stateContent

            Divider().opacity(0.6)

            footer
        }
        .padding(20)
        .frame(width: 460)
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 42, height: 42)
            } else {
                Image(systemName: "checkmark.square.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(ThingsTheme.accentBlue)
                    .frame(width: 42, height: 42)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("ThingsReminders")
                    .font(.system(size: 16, weight: .semibold))
                Text("当前版本 v\(bridge.currentAppVersion)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch bridge.updateState {
        case .idle, .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在从 GitHub 检查最新版本…")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 18)

        case .upToDate(let current, let latest, let checkedAt):
            let isAheadOfRemote: Bool = {
                guard let latest,
                      let currentSemVer = SemanticVersion(current),
                      let latestSemVer = SemanticVersion(latest) else {
                    return false
                }
                return currentSemVer > latestSemVer
            }()

            VStack(alignment: .leading, spacing: 6) {
                Label("当前已是最新版本", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ThingsTheme.logbookGreen)

                if isAheadOfRemote, let latest {
                    Text("当前版本 v\(current) 已高于最新公开发布 v\(latest)。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Text("已安装最新版本 v\(latest ?? current)。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Text("上次检查：\(Self.checkedTimeFormatter.string(from: checkedAt))")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.logbookGreen.opacity(0.08)))

        case .updateAvailable(let current, let release, _):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ThingsTheme.accentBlue)
                    Text("发现新版本 v\(release.version)")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("v\(current) → v\(release.version)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(ThingsTheme.accentBlue.opacity(0.12)))
                }

                if release.publishedAt != nil || release.dmgSizeBytes != nil {
                    HStack(spacing: 12) {
                        if let publishedAt = release.publishedAt {
                            Label(
                                "发布于 \(Self.releaseDateFormatter.string(from: publishedAt))",
                                systemImage: "calendar"
                            )
                        }
                        if let size = release.dmgSizeBytes, size > 0 {
                            Label(
                                "安装包 \(Self.byteCountFormatter.string(fromByteCount: size))",
                                systemImage: "internaldrive"
                            )
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }

                if !release.releaseNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("更新说明")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        ScrollView {
                            Text(NotesLinkDetector.attributedString(from: release.releaseNotes))
                                .font(.system(size: 12))
                                .foregroundStyle(.primary)
                                .tint(ThingsTheme.accentBlue)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .appScrollBarStyle(.slimOverlay)
                        }
                        .frame(maxHeight: 200)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.secondary.opacity(0.06))
                        )
                    }
                }

                HStack(spacing: 10) {
                    if let dmgURL = release.dmgDownloadURL {
                        Button {
                            NSWorkspace.shared.open(dmgURL)
                        } label: {
                            Label("下载安装包 (.dmg)", systemImage: "arrow.down.to.line")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ThingsTheme.accentBlue)
                    }

                    Button("查看发布页") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 2)
            }

        case .failed(_, let message):
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(ThingsTheme.overdueRed)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("检查更新失败")
                            .font(.system(size: 13, weight: .semibold))
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button("前往 GitHub 查看") {
                    NSWorkspace.shared.open(AppUpdateService.releasesPageURL)
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.overdueRed.opacity(0.08)))
        }
    }

    private var footer: some View {
        HStack {
            Button("重新检查") {
                onCheckNow()
            }
            .disabled(bridge.updateState.isChecking)

            Spacer()

            Button("关闭") {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
        }
    }
}
