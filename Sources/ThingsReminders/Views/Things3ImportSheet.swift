import AppKit
import SwiftUI
import ThingsRemindersCore

struct Things3ImportSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var includeCompleted = false
    @State private var skipDuplicates = true
    @State private var isReading = false
    @State private var isImporting = false
    @State private var snapshot: Things3Snapshot?
    @State private var report: Things3ImportReport?
    @State private var error: Things3ImportError?
    @State private var fallbackErrorMessage: String?
    @State private var progressProcessed = 0
    @State private var progressTotal = 0
    @State private var progressTitle = ""

    private let source = Things3AppleScriptSource()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ThingsTheme.accentBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("从 Things 3 导入")
                        .font(.system(size: 16, weight: .semibold))
                    Text("通过 Things 3 官方脚本接口读取任务，并复制到 Apple 提醒事项（不修改 Things 3 原数据）")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 8) {
                Toggle("跳过已存在的同名待办（防重复）", isOn: $skipDuplicates)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))

                VStack(alignment: .leading, spacing: 2) {
                    Toggle("同时导入已完成/已取消的历史任务", isOn: $includeCompleted)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12.5))
                    Text("开启后历史任务会进入「已完成」；如果任务较多，建议先仅导入未完成任务。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 20)
                }
            }
            .disabled(isReading || isImporting)
            .onChange(of: includeCompleted) { _, _ in
                snapshot = nil
                report = nil
            }

            if let snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    Label("已读取 Things 3 数据", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ThingsTheme.logbookGreen)

                    HStack(spacing: 14) {
                        statPill(label: "清单", value: snapshot.areas.count)
                        statPill(label: "分组", value: snapshot.projects.count)
                        statPill(label: "未完成", value: snapshot.openTodoCount)
                        if includeCompleted {
                            statPill(label: "已完成", value: snapshot.completedTodoCount)
                            if snapshot.canceledTodoCount > 0 {
                                statPill(label: "已取消", value: snapshot.canceledTodoCount)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.logbookGreen.opacity(0.08)))
            }

            if isImporting {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        ProgressView(
                            value: progressTotal > 0 ? Double(progressProcessed) : 0,
                            total: max(1, Double(progressTotal))
                        )
                        Text("\(progressProcessed)/\(progressTotal)")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if !progressTitle.isEmpty {
                        Text("正在复制：\(progressTitle)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.06)))
            }

            if let report {
                VStack(alignment: .leading, spacing: 6) {
                    Label("导入完成", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ThingsTheme.accentBlue)

                    Text("新建列表 \(report.createdLists) 个 · 复制待办 \(report.createdTasks) 项 · 跳过重复 \(report.skippedDuplicates) 项" + (report.failedTasks > 0 ? " · 失败 \(report.failedTasks) 项" : ""))
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)

                    if !report.errors.isEmpty {
                        Text(report.errors.prefix(3).joined(separator: "\n"))
                            .font(.system(size: 11))
                            .foregroundStyle(ThingsTheme.overdueRed)
                            .lineLimit(4)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.accentBlue.opacity(0.08)))
            }

            if let message = error?.localizedDescription ?? fallbackErrorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(ThingsTheme.overdueRed)
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if error == .automationPermissionDenied || error == .automationTimedOut {
                        HStack(spacing: 10) {
                            Button("打开系统设置 → 自动化") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .controlSize(.small)

                            Button("重试读取") {
                                readSnapshot()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.overdueRed.opacity(0.08)))
            }

            Divider().opacity(0.6)

            HStack {
                if isReading {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在读取 Things 3…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(report == nil ? "取消" : "关闭") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isImporting)

                if report == nil {
                    if snapshot == nil {
                        Button("读取 Things 3") {
                            readSnapshot()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ThingsTheme.accentBlue)
                        .disabled(isReading || isImporting)
                        .keyboardShortcut(.defaultAction)
                    } else {
                        Button("重新读取") {
                            readSnapshot()
                        }
                        .disabled(isReading || isImporting)

                        Button("开始复制到提醒事项") {
                            startImport()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ThingsTheme.accentBlue)
                        .disabled(isReading || isImporting)
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .dismissOnOutsideClick(when: !isReading && !isImporting)
    }

    private func statPill(label: String, value: Int) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.secondary.opacity(0.1)))
    }

    private func readSnapshot() {
        error = nil
        fallbackErrorMessage = nil
        report = nil
        isReading = true
        let wantCompleted = includeCompleted

        Task {
            defer { isReading = false }
            do {
                let loaded = try await source.fetchSnapshot(includeCompleted: wantCompleted)
                snapshot = loaded
            } catch let importErr as Things3ImportError {
                error = importErr
            } catch {
                fallbackErrorMessage = error.localizedDescription
            }
        }
    }

    private func startImport() {
        guard let snapshot else { return }
        error = nil
        fallbackErrorMessage = nil
        isImporting = true
        progressProcessed = 0
        progressTotal = includeCompleted ? snapshot.todos.count : snapshot.openTodoCount
        progressTitle = ""

        let options = Things3ImportOptions(
            includeCompleted: includeCompleted,
            skipDuplicates: skipDuplicates
        )

        Task {
            defer { isImporting = false }
            do {
                let result = try await state.importThings3Snapshot(snapshot, options: options) { progress in
                    Task { @MainActor in
                        progressProcessed = progress.processed
                        progressTotal = progress.total
                        progressTitle = progress.currentTitle
                    }
                }
                report = result
            } catch let importErr as Things3ImportError {
                error = importErr
            } catch {
                fallbackErrorMessage = error.localizedDescription
            }
        }
    }
}
