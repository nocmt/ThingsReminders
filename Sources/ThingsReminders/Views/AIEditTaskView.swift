import SwiftUI
import ThingsRemindersCore

struct AIEditTaskView: View {
    @Bindable var state: AppState
    let item: ReminderItem
    @State private var mode = TaskRevision.subtasks
    @State private var result = ""
    @State private var busy = false
    @State private var failure = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("AI 整理任务").font(.title2.bold())
            Picker("操作", selection: $mode) {
                ForEach(TaskRevision.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            .onChange(of: mode) { _, _ in result = ""; failure = "" }
            Text("将发送给已配置的 AI 服务").foregroundStyle(.secondary)
            ScrollView {
                Text(item.title + "\n" + item.notesBody).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 90)
            Divider()
            if !result.isEmpty {
                Text(mode == .notes ? "确认后替换正文" : "每行添加一项").font(.headline)
                TextEditor(text: $result).font(.body).scrollContentBackground(.hidden)
                    .padding(9).frame(height: 160).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(result.isEmpty ? "发送并生成" : "重新生成") { generate() }
                if !result.isEmpty {
                    Button("确认应用") {
                        busy = true
                        Task {
                            if await state.applyRevision(mode, text: result, to: item) { dismiss() }
                            else { failure = state.errorMessage ?? "请检查生成内容" }
                            busy = false
                        }
                    }.buttonStyle(.borderedProminent).disabled(result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.padding(24).frame(width: 520).disabled(busy).interactiveDismissDisabled(busy)
        .background(ThingsTheme.canvasBackground)
    }

    private func generate() {
        busy = true
        failure = ""
        let instruction = mode == .notes
            ? "润色任务描述，保留原事实和标签。返回一个任务，将新正文放在 notes。"
            : "\(mode.rawValue)，返回一个任务，在 subtasks 中给出各条简短内容。"
        Task {
            defer { busy = false }
            do {
                let service = DeepSeekAIService(configuration: AIConfigurationStore.shared.load())
                let prompt = instruction + "\n任务标题和正文如下\n" + item.title + "\n" + item.notesBody
                let plan = try await service.planTasks(messages: [AIMessage(role: "user", content: prompt)])
                guard let first = plan.tasks.first else { throw DeepSeekAIServiceError.noTasks }
                let output = mode == .notes ? first.notes : (plan.tasks.count == 1 ? first.subtasks : plan.tasks.map(\.title)).joined(separator: "\n")
                guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DeepSeekAIServiceError.noTasks }
                result = output
            } catch { failure = error.localizedDescription }
        }
    }
}
