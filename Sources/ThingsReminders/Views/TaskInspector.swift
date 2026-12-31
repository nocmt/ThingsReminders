import AppKit
import SwiftUI
import ThingsRemindersCore

struct TaskInspector: View {
    @Bindable var state: AppState

    var body: some View {
        Group {
            if state.selectedReminderIDs.count > 1 {
                placeholder("已选择 \(state.selectedReminderIDs.count) 个任务", icon: "checklist")
            } else if let id = state.selectedReminderID, let item = state.reminder(for: id) {
                TaskDetail(state: state, item: item).id(item.id)
            } else {
                placeholder("选择任务查看详情", icon: "doc.text")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThingsTheme.canvasBackground)
    }

    private func placeholder(_ title: String, icon: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 32, weight: .light))
            Text(title).font(.system(size: 14))
        }.foregroundStyle(.secondary)
    }
}

private struct TaskDetail: View {
    typealias Page = TaskActionMenu.Page
    enum Addition { case checklist, subtask }
    @Bindable var state: AppState
    let item: ReminderItem
    @State private var menu: Page?
    @State private var title: String?
    @State private var notes: String?
    @State private var pending: Task<Void, Never>?
    @State private var addition: Addition?
    @State private var checklistTitle = ""
    @State private var subtaskTitle = ""
    @State private var adding = false

    private var writable: Bool { state.list(for: item.listID)?.allowsContentModifications == true }
    private var flagColor: Color {
        switch item.priority {
        case .high: return ThingsTheme.overdueRed
        case .medium: return .orange
        case .low: return ThingsTheme.accentBlue
        case .none: return .secondary
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 9) {
                        IMEAwareTextField(text: Binding(get: { title ?? item.title }, set: {
                            title = $0
                            queueSave()
                        }), placeholder: "无标题", font: .systemFont(ofSize: 19, weight: .semibold),
                        isEnabled: writable, onSubmit: flush, onCancel: { title = nil }, onEndEditing: flush)
                            .frame(minHeight: 30)
                        Button { start(.checklist) } label: {
                            Image(systemName: "checklist").font(.system(size: 16)).frame(width: 30, height: 30)
                        }.buttonStyle(.plain).foregroundStyle(.secondary).help("添加检查项").disabled(!writable)
                    }
                    if let deadline = item.deadlineDate {
                        Label("截止 \(deadline.formatted(date: .long, time: .omitted))", systemImage: "flag")
                            .foregroundStyle(.secondary)
                    }
                    if let url = item.url {
                        Link(url.absoluteString, destination: url).lineLimit(2)
                    }
                    if !item.displayTags.isEmpty {
                        Text(item.displayTags.map { "#\($0)" }.joined(separator: "  ")).foregroundStyle(ThingsTheme.accentBlue)
                    }
                    notesEditor
                    checklist
                    subtasks
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().opacity(0.55)
            footer
        }
        .onChange(of: menu) { _, value in state.isRowPopoverPresented = value != nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in flush() }
        .onDisappear {
            if menu != nil { state.isRowPopoverPresented = false }
            flush()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ThingsCheckbox(isCompleted: item.isCompleted, priority: item.priority, size: 17) {
                Task { if await save() { await state.toggleComplete(id: item.id) } }
            }.disabled(!writable)
            Divider().frame(height: 18)
            menuButton(.date, "设置日期") {
                Label(item.effectiveScheduleDate?.formatted(date: .abbreviated, time: item.hasDueTime ? .shortened : .omitted)
                      ?? "设置日期", systemImage: "calendar")
                    .foregroundStyle(item.effectiveScheduleDate == nil ? Color.secondary : ThingsTheme.accentBlue)
                    .font(.system(size: 14)).lineLimit(1)
            }
            Spacer(minLength: 0)
            menuButton(.priority, "优先级") {
                Image(systemName: item.priority == .none ? "flag" : "flag.fill").foregroundStyle(flagColor)
            }
        }.padding(.horizontal, 22).frame(height: 58)
    }

    private var notesEditor: some View {
        LinkAwareNotesEditor(text: Binding(get: { notes ?? item.notesBody }, set: {
            notes = $0
            queueSave()
        }), font: .systemFont(ofSize: 15), minHeight: 44, maxHeight: 330, slashCommands: true,
        onChecklist: { start(.checklist) }, onSubtask: { start(.subtask) }, onTags: { present(.tags) }, onEndEditing: flush)
        .disabled(!writable)
        .overlay(alignment: .topLeading) {
            if (notes ?? item.notesBody).isEmpty {
                Text(writable ? "添加描述，输入 / 插入内容" : "无备注")
                    .font(.system(size: 15)).foregroundStyle(.tertiary)
                    .padding(.leading, 5).padding(.top, 3).allowsHitTesting(false)
            }
        }
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(item.checklist) { entry in
                HStack(spacing: 9) {
                    ThingsCheckbox(isCompleted: entry.isCompleted, size: 15) {
                        changeChecklist { entries in
                            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                                entries[index].isCompleted.toggle()
                            }
                        }
                    }
                    Text(entry.title).strikethrough(entry.isCompleted).font(.system(size: 14.5))
                    Spacer()
                    Button {
                        changeChecklist { $0.removeAll { $0.id == entry.id } }
                    } label: {
                        Image(systemName: "xmark").foregroundStyle(.secondary).frame(width: 25, height: 25)
                    }.buttonStyle(.plain).help("移除检查项")
                }
            }
            if addition == .checklist {
                input(.checklist, "输入检查项", text: $checklistTitle)
            } else if !item.checklist.isEmpty {
                addButton(.checklist, "添加检查项")
            }
        }.disabled(!writable)
    }

    private var subtasks: some View {
        let children = state.directSubtasks(of: item.id)
        return VStack(alignment: .leading, spacing: 7) {
            if !children.isEmpty {
                Divider()
                Text("子任务  \(children.filter(\.isCompleted).count)/\(children.count)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            }
            ForEach(children) { child in
                HStack(spacing: 9) {
                    ThingsCheckbox(isCompleted: child.isCompleted, priority: child.priority) {
                        Task { await state.toggleComplete(id: child.id) }
                    }.disabled(state.list(for: child.listID)?.allowsContentModifications != true)
                    Text(child.title).strikethrough(child.isCompleted).font(.system(size: 14.5))
                }.frame(minHeight: 27)
            }
            if writable {
                if addition == .subtask {
                    input(.subtask, "输入子任务", text: $subtaskTitle)
                } else {
                    addButton(.subtask, "添加子任务")
                }
            }
        }
    }

    private func start(_ kind: Addition) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        addition = kind
    }

    private func addButton(_ kind: Addition, _ label: String) -> some View {
        Button { start(kind) } label: {
            Label(label, systemImage: "plus").font(.system(size: 14)).foregroundStyle(.secondary).frame(minHeight: 32)
        }.buttonStyle(.plain)
    }

    private func input(_ kind: Addition, _ prompt: String, text: Binding<String>) -> some View {
        HStack {
            Image(systemName: kind == .checklist ? "square" : "plus").foregroundStyle(.secondary)
            IMEAwareTextField(text: text, placeholder: prompt, font: .systemFont(ofSize: 15),
                              autoFocus: true, onSubmit: {
                let input = text.wrappedValue
                let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !adding, !clean.isEmpty else { return }
                adding = true
                Task {
                    defer { adding = false }
                    if kind == .subtask {
                        guard await state.createSubtask(title: clean, parentID: item.id) != nil else { return }
                    } else {
                        guard var entries = state.reminder(for: item.id)?.checklist else { return }
                        entries.append(ChecklistItem(title: clean))
                        guard await save(checklist: entries) else { return }
                    }
                    if text.wrappedValue == input { text.wrappedValue = "" }
                }
            }, onCancel: { addition = nil })
        }.frame(minHeight: 32)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            menuButton(.move, "移动到") {
                Label(state.list(for: item.listID)?.displayTitle ?? "清单", systemImage: "tray")
                    .font(.system(size: 14)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if writable {
                menuButton(.tags, "标签") { Image(systemName: "tag") }
                menuButton(.main, "更多操作") { Image(systemName: "ellipsis") }
            } else {
                Label("只读", systemImage: "lock").foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 20).frame(height: 50)
    }

    private func menuButton<Content: View>(_ page: Page, _ title: String,
                                           @ViewBuilder label: () -> Content) -> some View {
        Button { present(page) } label: {
            label().font(.system(size: 16)).frame(minWidth: 32, minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title).disabled(!writable)
            .popover(isPresented: Binding(get: { menu == page }, set: { if !$0 && menu == page { menu = nil } })) {
                TaskActionMenu(state: state, id: item.id, initialPage: page) { menu = nil }
            }
    }

    private func present(_ page: Page) {
        Task { if await save() { menu = page } }
    }

    private func changeChecklist(_ edit: (inout [ChecklistItem]) -> Void) {
        guard var entries = state.reminder(for: item.id)?.checklist else { return }
        edit(&entries)
        Task { await save(checklist: entries) }
    }

    private func queueSave() {
        pending?.cancel()
        pending = Task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            // EventKit trims trailing blank lines, so retain the active editor's
            // buffer while composing the next paragraph or a slash command.
            await save(keepEditing: true)
        }
    }

    private func flush() {
        pending?.cancel()
        guard title != nil || notes != nil else { return }
        Task { await save() }
    }

    @discardableResult
    private func save(checklist: [ChecklistItem]? = nil, keepEditing: Bool = false) async -> Bool {
        let editedTitle = title
        let editedNotes = notes
        guard editedTitle != nil || editedNotes != nil || checklist != nil else { return true }
        let saved = await state.editTaskText(id: item.id, title: editedTitle, notes: editedNotes, checklist: checklist)
        if saved {
            if title == editedTitle { title = nil }
            if notes == editedNotes && (!keepEditing || editedNotes == state.reminder(for: item.id)?.notesBody) {
                notes = nil
            }
        }
        return saved
    }
}
