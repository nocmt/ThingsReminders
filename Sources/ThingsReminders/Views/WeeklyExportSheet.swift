import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ThingsRemindersCore

struct WeeklyExportSheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var options = WeeklyMarkdownReport.Options(year: Calendar(identifier: .gregorian).component(.year, from: Date()))
    @State private var feedback = ""
    @State private var failed = false

    var body: some View {
        let report = WeeklyMarkdownReport(items: state.reminders, lists: state.lists, options: options)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("按周导出 Markdown").font(.title2.bold())
                Spacer()
                Text("完成 \(report.completedCount) 项 · 共 \(report.count) 项 · \(report.weekCount) 周")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Stepper("\(String(options.year)) 年", value: $options.year, in: 1900...9999)
                    .fixedSize()
                Picker("周期", selection: $options.period) {
                    ForEach(WeeklyMarkdownReport.Period.allCases, id: \.self) { period in
                        Text(period.rawValue).tag(period)
                    }
                }.frame(width: 154)
                Picker("清单", selection: $options.listID) {
                    Text("全部清单").tag(nil as String?)
                    ForEach(state.lists) { list in
                        Text(list.qualifiedDisplayTitle).tag(Optional(list.id))
                    }
                }
            }
            HStack(spacing: 15) {
                Toggle("备注与检查项", isOn: $options.includeNotes)
                Toggle("显示时间", isOn: $options.includeTimes)
                Toggle("含已排期待办", isOn: $options.includePending)
                Toggle("含已取消", isOn: $options.includeCanceled)
            }.toggleStyle(.checkbox)
            Text("每周一开始，已完成按完成日归周，未完成按排期归周。无排期的未完成任务不导出。")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                Text(report.count == 0 ? "所选范围内没有符合条件的任务" : report.markdown)
                    .font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading).padding(16)
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.07)))
            .id(options.period.rawValue + String(options.year) + (options.listID ?? ""))
            if report.missingCompletionCount > 0 {
                Text("所选清单有 \(report.missingCompletionCount) 项缺少完成时间，无法归周，已跳过。")
                    .font(.callout).foregroundStyle(.orange)
            }
            if !feedback.isEmpty {
                Text(feedback).foregroundStyle(failed ? Color.red : Color.secondary).lineLimit(3)
            } else if options.period == .year {
                Text("更新年报只替换标记之间的内容。请把手写总结放在标记外。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Group {
                    Button("复制") {
                        NSPasteboard.general.clearContents()
                        let copied = NSPasteboard.general.setString(report.markdown, forType: .string)
                        failed = !copied
                        feedback = copied ? "已复制 Markdown" : "复制失败"
                    }
                    if options.period == .year {
                        Button("更新已有年报…") { save(report, update: true) }
                    }
                    Button("另存为…") { save(report, update: false) }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }.disabled(report.count == 0 || state.isLoading)
            }
        }
        .padding(22)
        .frame(width: 660, height: 560)
        .onChange(of: options) { _, _ in feedback = "" }
    }

    private func save(_ report: WeeklyMarkdownReport, update: Bool) {
        do {
            let panel: NSSavePanel = update ? NSOpenPanel() : NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            if !update {
                panel.nameFieldStringValue = report.title.replacingOccurrences(of: "/", with: "-") + ".md"
            }
            panel.prompt = update ? "选择年报" : "保存"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            if update {
                let original = try Data(contentsOf: url)
                guard let text = String(data: original, encoding: .utf8) else {
                    throw WeeklyMarkdownReport.UpdateError.invalidFile
                }
                let result = try report.updating(text)
                let alert = NSAlert()
                alert.messageText = "更新「\(url.lastPathComponent)」？"
                alert.informativeText = "自动区域将替换为本次预览的 \(report.count) 项记录，区域内的手动编辑也会被替换。区域外的内容将保留。"
                alert.addButton(withTitle: "更新记录")
                alert.addButton(withTitle: "取消")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                guard try Data(contentsOf: url) == original else {
                    failed = true
                    feedback = "文件已在其他地方修改，请重新选择文件。"
                    return
                }
                try Data(result.utf8).write(to: url, options: .atomic)
            } else {
                guard !FileManager.default.fileExists(atPath: url.path) else {
                    failed = true
                    feedback = "为保护手写内容，请另选新文件名，或使用「更新已有年报」。"
                    return
                }
                try Data(report.markdown.utf8).write(to: url, options: .withoutOverwriting)
            }
            failed = false
            feedback = "已保存至 \(url.lastPathComponent)"
        } catch {
            failed = true
            feedback = error.localizedDescription
        }
    }
}
