import SwiftUI
import ThingsRemindersCore

private struct AIChatItem: Identifiable, Equatable {
    enum Role: String { case user, assistant }
    let id = UUID()
    let role: Role
    let content: String
}

struct AIAssistantView: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings

    @State private var messages: [AIChatItem] = [
        AIChatItem(role: .assistant, content: "把一堆想法、会议记录或零散事项发给我，我会整理成待办任务和子任务。创建前会先展示预览。")
    ]
    @Binding var input: String
    @State private var loading = false
    @State private var creating = false
    @State private var errorMessage: String?
    @State private var pendingPlan: [AIPlannedTask] = []
    @State private var targetListID = ""
    @FocusState private var inputFocused: Bool

    private let configurationStore = AIConfigurationStore.shared

    private var writableLists: [ReminderList] {
        state.lists.filter { $0.allowsContentModifications }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            conversation
            if let errorMessage {
                errorBanner(errorMessage)
            }
            Divider().opacity(0.55)
            composer
        }
        .frame(width: 760, height: 650)
        .background(ThingsTheme.canvasBackground)
        .onAppear {
            if targetListID.isEmpty {
                targetListID = state.primaryInboxList?.id ?? writableLists.first?.id ?? ""
            }
            inputFocused = true
        }
        .onExitCommand { if !creating { dismiss() } }
        .dismissOnOutsideClick(when: !creating && !loading && pendingPlan.isEmpty)
        .interactiveDismissDisabled(creating)
    }

    private func openAISettings() {
        PreferencesSection.selectAI()
        openSettings()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(ThingsTheme.accentBlue)
            Text("AI 创建待办")
                .font(.system(size: 18, weight: .semibold))
            Spacer()
            if !messages.dropFirst().isEmpty {
                Button("清空对话") {
                    messages = [AIChatItem(role: .assistant, content: "把一堆想法、会议记录或零散事项发给我，我会整理成待办任务和子任务。创建前会先展示预览。")]
                    pendingPlan = []
                    errorMessage = nil
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }
            Button {
                openAISettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("打开 AI 设置")
            .accessibilityLabel("打开 AI 设置")
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.secondary.opacity(0.1), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .disabled(creating)
            .help("关闭")
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 20)
        .frame(height: 58)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(messages) { message in
                        messageBubble(message)
                            .id(message.id)
                    }
                    if !pendingPlan.isEmpty {
                        planPreview
                    }
                    if loading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("DeepSeek 正在整理任务…")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .appScrollBarStyle(.slimOverlay)
            .onChange(of: messages) { _, items in
                guard let last = items.last else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: pendingPlan.count) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("plan-preview", anchor: .bottom)
                }
            }
        }
    }

    private func messageBubble(_ message: AIChatItem) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 90) }
            Text(message.content)
                .font(.system(size: 14))
                .lineSpacing(3)
                .textSelection(.enabled)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .foregroundStyle(message.role == .user ? Color.white : Color.primary)
                .background(
                    message.role == .user ? ThingsTheme.accentBlue : Color.secondary.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            if message.role == .assistant { Spacer(minLength: 90) }
        }
    }

    private var planPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .foregroundStyle(ThingsTheme.accentBlue)
                Text("创建预览")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(pendingPlan.count) 个待办")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("创建到", selection: $targetListID) {
                    ForEach(writableLists) { list in
                        Text(list.qualifiedDisplayTitle).tag(list.id)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .help("选择任务创建到的清单或分组")
            }

            ForEach(pendingPlan) { task in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(priorityColor(task.priority))
                            .frame(width: 7, height: 7)
                            .padding(.top, 5)
                        Text(task.title)
                            .font(.system(size: 14, weight: .medium))
                        Spacer(minLength: 4)
                        if let due = task.dueDate {
                            Text(due.formatted(date: .abbreviated, time: task.hasDueTime ? .shortened : .omitted))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            pendingPlan.removeAll { $0.id == task.id }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("从预览中移除")
                    }
                    if !task.tags.isEmpty {
                        Text(task.tags.map { "#" + $0 }.joined(separator: "  "))
                            .font(.system(size: 11.5))
                            .foregroundStyle(ThingsTheme.accentBlue)
                            .padding(.leading, 15)
                    }
                    ForEach(Array(task.subtasks.enumerated()), id: \.offset) { _, subtask in
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                            Text(subtask)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 17)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                Spacer()
                Button {
                    createTasks()
                } label: {
                    if creating {
                        ProgressView().controlSize(.small).frame(width: 100)
                    } else {
                        Text("创建 \(pendingPlan.count) 个待办").frame(minWidth: 100)
                    }
                }
                .buttonStyle(AccentActionStyle())
                .disabled(pendingPlan.isEmpty || creating || targetListID.isEmpty)
            }
        }
        .id("plan-preview")
        .padding(13)
        .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.14), lineWidth: 1)
        }
    }

    private func priorityColor(_ priority: TaskPriority) -> Color {
        switch priority {
        case .high: return ThingsTheme.overdueRed
        case .medium: return .orange
        case .low: return ThingsTheme.accentBlue
        case .none: return .secondary
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(ThingsTheme.overdueRed)
            Text(message)
                .font(.system(size: 12.5))
                .lineLimit(2)
            Spacer()
            if !configurationStore.load().isConfigured {
                Button("打开设置") { openAISettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ThingsTheme.accentBlue)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(ThingsTheme.overdueRed.opacity(0.08))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $input)
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .focused($inputFocused)
                    .frame(height: 74)
                    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.16), lineWidth: 1)
                    }
                if input.isEmpty {
                    Text("例如：下周要完成产品发布，整理需求、测试、发布说明和复盘…")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 13)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 8) {
                Text("⌘↩ 发送")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    send()
                } label: {
                    if loading {
                        ProgressView().controlSize(.small).frame(width: 70)
                    } else {
                        Label("发送", systemImage: "paperplane.fill").frame(minWidth: 70)
                    }
                }
                .buttonStyle(AccentActionStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(loading || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func send() {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !loading else { return }
        let configuration = configurationStore.load()
        guard configuration.isConfigured else {
            errorMessage = DeepSeekAIServiceError.notConfigured.localizedDescription
            return
        }

        messages.append(AIChatItem(role: .user, content: prompt))
        input = ""
        errorMessage = nil
        loading = true
        let history = messages.map { AIMessage(role: $0.role.rawValue, content: $0.content) }
        let previous = pendingPlan

        Task { @MainActor in
            do {
                let result = try await DeepSeekAIService(configuration: configuration)
                    .planTasks(messages: history, previousPlan: previous)
                pendingPlan = result.tasks
                messages.append(AIChatItem(role: .assistant, content: result.assistantMessage))
            } catch {
                errorMessage = error.localizedDescription
            }
            loading = false
        }
    }

    private func createTasks() {
        guard !pendingPlan.isEmpty, !creating, !targetListID.isEmpty else { return }
        creating = true
        errorMessage = nil
        let plan = pendingPlan
        Task { @MainActor in
            let count = await state.createTasksFromAIPlan(plan, targetListID: targetListID)
            creating = false
            if count > 0 {
                pendingPlan = []
                messages.append(AIChatItem(role: .assistant, content: "已创建 \(count) 个待办任务及其子任务。"))
            } else {
                errorMessage = state.errorMessage ?? "创建任务失败。"
            }
        }
    }
}
