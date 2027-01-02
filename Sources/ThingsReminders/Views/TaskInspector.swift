import AppKit
import SwiftUI
import UniformTypeIdentifiers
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
    @State private var showingContentActions = false
    @State private var title: String?
    @State private var notes: String?
    @State private var lastSavedNotes: String?
    @State private var pending: Task<Void, Never>?
    @State private var addition: Addition?
    @State private var checklistTitle = ""
    @State private var subtaskTitle = ""
    @State private var adding = false
    @State private var editingChecklistID: UUID?
    @State private var checklistEditTitle = ""
    @State private var checklistDropTarget: UUID?
    @State private var markdownCommand: MarkdownEditorCommand?
    @State private var showMarkdownOutline = false
    @State private var hoveredMarkdownAction = ""
    @State private var attachments: [TaskAttachment] = []
    @State private var hoveredAttachmentID: UUID?
    @State private var previewAttachment: TaskAttachment?
    private let attachmentStore = TaskAttachmentStore.shared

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
            ScrollViewReader { reader in
                ScrollView {
                    detailContent
                }
                .onChange(of: addition) { _, kind in
                    if kind != nil { reader.scrollTo("addition", anchor: .center) }
                }
            }
            Divider().opacity(0.55)
            footer
        }
        .onChange(of: menu) { _, value in state.isRowPopoverPresented = value != nil || showingContentActions }
        .onChange(of: showingContentActions) { _, value in state.isRowPopoverPresented = value || menu != nil }
        .onAppear { loadAttachments() }
        .onReceive(NotificationCenter.default.publisher(for: .taskAttachmentsDidChange)) { notification in
            guard notification.object as? String == item.stableLinkID else { return }
            loadAttachments()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in flush() }
        .onDisappear {
            if menu != nil || showingContentActions { state.isRowPopoverPresented = false }
            flush()
        }
        .sheet(item: $previewAttachment) { attachment in
            if let url = attachmentStore.resolveURL(for: attachment) {
                AttachmentPreviewSheet(attachment: attachment, url: url)
            } else {
                ContentUnavailableView(
                    "无法预览图片",
                    systemImage: "photo.badge.exclamationmark",
                    description: Text("附件文件已移动或不存在")
                )
                .frame(width: 460, height: 300)
            }
        }
    }

    private var detailContent: some View {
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
                FlowChipsView(spacing: 6) {
                    ForEach(item.displayTags, id: \.self) { tag in
                        HStack(spacing: 1) {
                            Text("#" + tag).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                            if writable {
                                Button {
                                    pending?.cancel()
                                    Task { await save(removingTag: tag) }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                        .frame(width: 26, height: 28).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("从此任务移除 #\(tag)")
                                .accessibilityLabel("移除标签 \(tag)")
                            }
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.leading, 10).padding(.trailing, writable ? 0 : 10)
                        .frame(minHeight: 28)
                        .background(ThingsTheme.accentBlue.opacity(0.10), in: Capsule())
                    }
                }
            }
            notesEditor
            attachmentsSection
            checklist
            subtasks
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ThingsCheckbox(isCompleted: item.isCompleted, priority: item.priority, size: 17) {
                Task { if await save() { await state.toggleComplete(id: item.id) } }
            }.disabled(!writable)
            Divider().frame(height: 18)
            menuButton(.date, "设置日期") {
                Label(TaskDateFormatter.scheduleText(for: item) ?? "设置日期", systemImage: "calendar")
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
        let currentNotes = notes ?? item.notesBody
        let outline = MarkdownOutline.parse(currentNotes)
        return VStack(alignment: .leading, spacing: 6) {
            if writable {
                markdownToolbar(hasHeadings: !outline.nodes.isEmpty)
            }
            LinkAwareNotesEditor(
                text: Binding(get: { notes ?? item.notesBody }, set: {
                    notes = $0
                    queueSave()
                }),
                font: .systemFont(ofSize: 15),
                minHeight: 44,
                maxHeight: 330,
                slashCommands: true,
                onChecklist: { start(.checklist) },
                onSubtask: { start(.subtask) },
                onTags: { present(.tags) },
                onPasteImage: { addClipboardScreenshot() },
                onEndEditing: flush,
                formatCommand: markdownCommand
            )
            .disabled(!writable)
            .overlay(alignment: .topLeading) {
                if currentNotes.isEmpty {
                    Text(writable ? "添加描述，输入 / 插入内容" : "无备注")
                        .font(.system(size: 15)).foregroundStyle(.tertiary)
                        .padding(.leading, 5).padding(.top, 3).allowsHitTesting(false)
                }
            }
            if showMarkdownOutline {
                markdownOutlineView(outline)
            }
        }
    }

    private func markdownToolbar(hasHeadings: Bool) -> some View {
        HStack(spacing: 2) {
            markdownButton("H1", help: "一级标题", action: .heading(1)).keyboardShortcut("1", modifiers: [.command, .option])
            markdownButton("H2", help: "二级标题", action: .heading(2)).keyboardShortcut("2", modifiers: [.command, .option])
            markdownButton("H3", help: "三级标题", action: .heading(3)).keyboardShortcut("3", modifiers: [.command, .option])
            Divider().frame(height: 15).padding(.horizontal, 3)
            markdownButton(systemImage: "bold", help: "粗体", action: .bold).keyboardShortcut("b", modifiers: .command)
            markdownButton(systemImage: "italic", help: "斜体", action: .italic).keyboardShortcut("i", modifiers: .command)
            markdownButton(systemImage: "highlighter", help: "高亮", action: .highlight).keyboardShortcut("h", modifiers: [.command, .shift])
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.14)) { showMarkdownOutline.toggle() }
            } label: {
                Label("大纲", systemImage: "list.bullet.indent")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(showMarkdownOutline ? ThingsTheme.accentBlue : Color.secondary)
                    .padding(.horizontal, 7)
                    .frame(height: 25)
                    .background(showMarkdownOutline ? ThingsTheme.accentBlue.opacity(0.11) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasHeadings)
            .help(hasHeadings ? "折叠查看标题大纲" : "使用 # 标题后可使用大纲")
            .keyboardShortcut("o", modifiers: [.command, .option])
            .accessibilityLabel("标题大纲")
        }
        .padding(.horizontal, 5)
        .frame(height: 30)
        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func markdownButton(_ title: String, help: String,
                                action: MarkdownEditorCommand.Action) -> some View {
        markdownButton(label: AnyView(Text(title).font(.system(size: 10.5, weight: .bold))), help: help, action: action)
    }

    private func markdownButton(systemImage: String, help: String,
                                action: MarkdownEditorCommand.Action) -> some View {
        markdownButton(label: AnyView(Image(systemName: systemImage).font(.system(size: 12, weight: .semibold))),
                       help: help, action: action)
    }

    private func markdownButton(label: AnyView, help: String,
                                action: MarkdownEditorCommand.Action) -> some View {
        Button {
            markdownCommand = MarkdownEditorCommand(action: action)
        } label: {
            label
                .foregroundStyle(hoveredMarkdownAction == help ? ThingsTheme.accentBlue : Color.secondary)
                .frame(width: 25, height: 25)
                .background(hoveredMarkdownAction == help ? ThingsTheme.hoverRowBackground : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { inside in
            if inside { hoveredMarkdownAction = help }
            else if hoveredMarkdownAction == help { hoveredMarkdownAction = "" }
        }
    }

    private func markdownOutlineView(_ document: MarkdownOutlineDocument) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if !document.preamble.isEmpty {
                    Text(document.preamble)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                ForEach(document.nodes) { node in
                    MarkdownOutlineNodeView(node: node)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 170)
        .background(Color.secondary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.12), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var attachmentsSection: some View {
        if writable || !attachments.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("附件")
                        .font(.system(size: 13, weight: .semibold))
                    if !attachments.isEmpty {
                        Text("\(attachments.count)")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if writable {
                        Button {
                            addClipboardScreenshot()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "photo.on.rectangle")
                                Text("粘贴截图")
                                Text("⌘V")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("粘贴剪贴板中的截图（⌘V）")

                        Button {
                            chooseAttachmentFiles()
                        } label: {
                            Label("添加文件", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ThingsTheme.accentBlue)
                        .help("选择文件并保存快捷引用")
                    }
                }
                .foregroundStyle(.secondary)

                if attachments.isEmpty {
                    Text("粘贴截图（⌘V），或选择文件建立快捷引用")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 2)
                        .padding(.bottom, 2)
                } else {
                    ForEach(attachments) { attachment in
                        attachmentRow(attachment)
                    }
                }
            }
            .contentShape(Rectangle())
            .contextMenu {
                if writable {
                    Button("粘贴截图") { addClipboardScreenshot() }
                        .disabled(!TaskAttachmentClipboard.containsScreenshot)
                    Button("添加文件引用…") { chooseAttachmentFiles() }
                }
            }
            .padding(10)
            .background(Color.secondary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.10), lineWidth: 1)
            }
        }
    }

    private func attachmentRow(_ attachment: TaskAttachment) -> some View {
        let url = attachmentStore.resolveURL(for: attachment)
        let missing = url == nil
        return Button {
            if attachment.kind == .image, url != nil {
                previewAttachment = attachment
            } else {
                openAttachment(attachment)
            }
        } label: {
            HStack(spacing: 9) {
                attachmentThumbnail(attachment, url: url)
                VStack(alignment: .leading, spacing: 1) {
                    Text(attachment.name)
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(missing ? "文件已移动或不存在" : (attachment.isFileReference ? "文件引用" : "已保存截图"))
                        .font(.system(size: 11))
                        .foregroundStyle(missing ? ThingsTheme.overdueRed : Color.secondary)
                }
                Spacer(minLength: 4)
                if missing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(ThingsTheme.overdueRed)
                } else {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(hoveredAttachmentID == attachment.id ? ThingsTheme.hoverRowBackground : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(missing ? "附件文件不存在" : "打开 \(attachment.name)")
        .onHover { inside in
            if inside { hoveredAttachmentID = attachment.id }
            else if hoveredAttachmentID == attachment.id { hoveredAttachmentID = nil }
        }
        .animation(ThingsMotion.hover, value: hoveredAttachmentID == attachment.id)
        .contextMenu {
            if attachment.kind == .image {
                Button("查看大图") { previewAttachment = attachment }.disabled(missing)
            }
            Button("打开") { openAttachment(attachment) }.disabled(missing)
            Button("在 Finder 中显示") {
                guard let url = attachmentStore.resolveURL(for: attachment) else { return }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }.disabled(missing)
            if writable {
                Divider()
                Button("粘贴截图") { addClipboardScreenshot() }
                    .disabled(!TaskAttachmentClipboard.containsScreenshot)
                Button("移除附件", role: .destructive) { removeAttachment(attachment) }
            }
        }
    }

    @ViewBuilder
    private func attachmentThumbnail(_ attachment: TaskAttachment, url: URL?) -> some View {
        if attachment.kind == .image, let url, let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
                }
        } else {
            Image(systemName: attachment.kind == .image ? "photo" : "doc")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(attachment.isFileReference ? ThingsTheme.accentBlue : Color.secondary)
                .frame(width: 44, height: 30)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func loadAttachments() {
        do {
            attachments = try attachmentStore.attachments(for: item.stableLinkID)
        } catch {
            state.errorMessage = error.localizedDescription
        }
    }

    private func addClipboardScreenshot() {
        guard writable else { return }
        do {
            let attachment = try TaskAttachmentClipboard.pasteScreenshot(to: item.stableLinkID)
            if !attachments.contains(where: { $0.id == attachment.id }) {
                attachments.insert(attachment, at: 0)
            }
            state.errorMessage = nil
        } catch {
            state.errorMessage = error.localizedDescription
        }
    }

    private func chooseAttachmentFiles() {
        guard writable else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "添加引用"
        guard panel.runModal() == .OK else { return }
        do {
            for url in panel.urls {
                _ = try attachmentStore.addFileReference(taskID: item.stableLinkID, url: url)
            }
            attachments = try attachmentStore.attachments(for: item.stableLinkID)
            state.errorMessage = nil
        } catch {
            state.errorMessage = error.localizedDescription
        }
    }

    private func openAttachment(_ attachment: TaskAttachment) {
        guard let url = attachmentStore.resolveURL(for: attachment) else {
            state.errorMessage = "附件文件已移动或不存在：\(attachment.name)"
            return
        }
        _ = url.startAccessingSecurityScopedResource()
        NSWorkspace.shared.open(url)
    }

    private func removeAttachment(_ attachment: TaskAttachment) {
        do {
            try attachmentStore.remove(id: attachment.id)
            attachments.removeAll { $0.id == attachment.id }
        } catch {
            state.errorMessage = error.localizedDescription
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
                    if editingChecklistID == entry.id {
                        IMEAwareTextField(
                            text: $checklistEditTitle,
                            placeholder: "检查项标题",
                            font: .systemFont(ofSize: 14.5),
                            autoFocus: true,
                            onSubmit: { commitChecklistEdit(entry.id) },
                            onCancel: { cancelChecklistEdit() },
                            onEndEditing: { commitChecklistEdit(entry.id) },
                            onDeleteBackwardWhenEmpty: { deleteChecklistItemFromKeyboard(entry.id) }
                        )
                    } else {
                        Button {
                            beginChecklistEdit(entry)
                        } label: {
                            Text(entry.title)
                                .strikethrough(entry.isCompleted)
                                .font(.system(size: 14.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("点击编辑检查项")
                    }
                    Spacer()
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .frame(width: 18, height: 26)
                        .help("拖动调整顺序")
                    Button {
                        changeChecklist { $0.removeAll { $0.id == entry.id } }
                    } label: {
                        Image(systemName: "xmark").foregroundStyle(.secondary).frame(width: 25, height: 25)
                    }.buttonStyle(.plain).help("移除检查项")
                }
                .padding(.horizontal, 4)
                .background(checklistDropTarget == entry.id ? ThingsTheme.accentBlue.opacity(0.09) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
                .draggable(entry.id.uuidString)
                .dropDestination(for: String.self) { values, _ in
                    guard let raw = values.first, let sourceID = UUID(uuidString: raw) else { return false }
                    let reordered = ChecklistItem.reordering(item.checklist, moving: sourceID, after: entry.id)
                    guard reordered != item.checklist else { return false }
                    changeChecklist { $0 = reordered }
                    checklistDropTarget = nil
                    return true
                } isTargeted: { targeted in
                    checklistDropTarget = targeted ? entry.id : nil
                }
            }
            if addition == .checklist {
                input(.checklist, "输入检查项", text: $checklistTitle,
                      onDeleteBackwardWhenEmpty: { addition = nil })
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
                let editable = state.list(for: child.listID)?.allowsContentModifications == true
                HStack(spacing: 9) {
                    ThingsCheckbox(isCompleted: child.isCompleted, priority: child.priority) {
                        Task { await state.toggleComplete(id: child.id) }
                    }
                    .disabled(!editable)
                    Text(child.title)
                        .strikethrough(child.isCompleted)
                        .font(.system(size: 14.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if editable {
                        Button(role: .destructive) { deleteChild(child) } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("删除子任务")
                        .accessibilityLabel("删除子任务「\(child.title)」")
                    }
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
                .contextMenu {
                    if editable {
                        Button("删除子任务", systemImage: "trash", role: .destructive) { deleteChild(child) }
                    }
                }
                .disabled(state.bridge.pendingTrashIDs.contains(child.id))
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

    private func deleteChild(_ child: ReminderItem) {
        Task {
            // The inspector selection is the parent. Only trash this particular child.
            guard state.directSubtasks(of: item.id).contains(where: { $0.id == child.id }),
                  state.list(for: child.listID)?.allowsContentModifications == true else { return }
            await state.deleteItem(id: child.id)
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

    private func input(_ kind: Addition, _ prompt: String, text: Binding<String>,
                       onDeleteBackwardWhenEmpty: (() -> Void)? = nil) -> some View {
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
            }, onCancel: { addition = nil }, onDeleteBackwardWhenEmpty: onDeleteBackwardWhenEmpty)
        }.frame(minHeight: 32).id("addition")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            let location = state.taskLocation(for: item.listID)
            menuButton(.move, "移动到…（当前位于 \(state.locationTitle(location))）") {
                Label(state.locationTitle(location, compact: true),
                      systemImage: location == .unfiled ? "tray" : "folder")
                    .font(.system(size: 14)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if writable {
                menuButton(.tags, "标签") { Image(systemName: "tag") }
            } else {
                Label("只读", systemImage: "lock").foregroundStyle(.secondary)
            }
            Button {
                pending?.cancel()
                Task {
                    guard await save(), state.selectedReminderID == item.id else { return }
                    showingContentActions = true
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium))
                    .frame(width: 34, height: 36).contentShape(Rectangle())
                    .background(showingContentActions ? Color.secondary.opacity(0.1) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).help("更多操作").accessibilityLabel("更多操作")
            .popover(isPresented: $showingContentActions, arrowEdge: .bottom) {
                TaskContentActions(state: state, item: state.reminder(for: item.id) ?? item,
                                   writable: writable, dismiss: { showingContentActions = false },
                                   addSubtask: { start(.subtask) }, addChecklist: { start(.checklist) },
                                   editTags: { present(.tags) })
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

    private func beginChecklistEdit(_ entry: ChecklistItem) {
        guard writable else { return }
        editingChecklistID = entry.id
        checklistEditTitle = entry.title
    }

    private func cancelChecklistEdit() {
        editingChecklistID = nil
        checklistEditTitle = ""
    }

    private func commitChecklistEdit(_ id: UUID) {
        guard editingChecklistID == id else { return }
        let title = checklistEditTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        editingChecklistID = nil
        checklistEditTitle = ""
        guard !title.isEmpty, let existing = state.reminder(for: item.id)?.checklist.first(where: { $0.id == id }),
              existing.title != title else { return }
        changeChecklist { entries in
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
            entries[index].title = title
        }
    }

    private func deleteChecklistItemFromKeyboard(_ id: UUID) {
        editingChecklistID = nil
        checklistEditTitle = ""
        changeChecklist { entries in
            entries.removeAll { $0.id == id }
        }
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
    private func save(checklist: [ChecklistItem]? = nil, keepEditing: Bool = false,
                      removingTag: String? = nil) async -> Bool {
        let editedTitle = title
        let editedNotes = notes
        guard editedTitle != nil || editedNotes != nil || checklist != nil || removingTag != nil else { return true }
        let saved = await state.editTaskText(id: item.id, title: editedTitle, notes: editedNotes,
                                             checklist: checklist, previousNotes: lastSavedNotes, removingTag: removingTag)
        if saved {
            if title == editedTitle { title = nil }
            // EventKit moves tag-only lines out of the notes body. Retain the saved
            // editor text while typing so backspacing that line removes its tags too.
            let retainBuffer = keepEditing && editedNotes != state.reminder(for: item.id)?.notesBody
            lastSavedNotes = retainBuffer ? editedNotes : nil
            if notes == editedNotes && !retainBuffer { notes = nil }
        }
        return saved
    }
}

/// Content actions for a single inspector. Scheduling and moving remain in the header and footer.
struct TaskContentActions: View {
    let state: AppState
    let item: ReminderItem
    let writable: Bool
    let dismiss: () -> Void
    let addSubtask: () -> Void
    let addChecklist: () -> Void
    let editTags: () -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(spacing: 1) {
            if writable {
                action("AI 整理任务", "sparkles") { state.revisionTarget = item }
                action("添加子任务", "arrow.turn.down.right", addSubtask)
                action("添加检查项", "checklist", addChecklist)
                action(item.isPinned ? "取消置顶" : "置顶", item.isPinned ? "pin.slash" : "pin") {
                    Task { await state.toggleTagOnSelected(ReminderItem.pinTag) }
                }
                action("开始番茄专注", "timer") {
                    state.startFocus(taskID: item.id, mode: .pomodoro)
                }
                if item.isCompleted {
                    action("重新打开", "arrow.uturn.backward") { Task { await state.toggleComplete(id: item.id) } }
                } else {
                    action("放弃", "xmark.square") { Task { await state.cancelSelected() } }
                }
                action("标签", "tag", editTags)
                Divider().padding(.vertical, 4)
                action("展开编辑", "square.and.pencil") { state.expandedReminderID = item.id }
                if item.isSubtask {
                    action("查看父任务", "arrow.turn.up.left") { state.navigateToParent(of: item.id) }
                    action("移出为独立任务", "arrow.up.forward.square") { Task { await state.detachSelectedFromParent() } }
                } else {
                    action("转换为分组", "folder.badge.plus") { Task { await state.convertSelectedToProject() } }
                }
                action("创建副本", "square.on.square") { Task { await state.duplicateSelected() } }
            }
            action("复制任务链接", "link") { copy(item.taskLink) }
            action("复制任务标题", "doc.on.doc") { copy(item.title) }
            if let url = item.url {
                action("复制链接", "link") { copy(url.absoluteString) }
            }
            action("导出 Markdown…", "square.and.arrow.up", export)
            action("打印…", "printer", printTask)
            if writable {
                Divider().padding(.vertical, 4)
                action("删除", "trash", destructive: true) { Task { await state.deleteItem(id: item.id) } }
            }
        }
        .padding(7).frame(width: 200)
        .background(ThingsTheme.cardBackground)
        .onExitCommand(perform: dismiss)
    }

    private func action(_ title: String, _ icon: String, destructive: Bool = false,
                        _ perform: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            // Give the field editor back to the detail view before opening another control.
            DispatchQueue.main.async {
                guard state.selectedReminderID == item.id, state.selectedReminderIDs.count <= 1 else { return }
                perform()
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).frame(width: 18)
                Text(title)
                Spacer(minLength: 0)
            }
            .font(.system(size: 14))
            .foregroundStyle(destructive ? ThingsTheme.overdueRed : Color.primary)
            .padding(.horizontal, 11).frame(height: 34)
            .background(hovered == title ? Color.secondary.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over in
            if over { hovered = title } else if hovered == title { hovered = nil }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var markdown: String {
        item.detailMarkdown(list: state.list(for: item.listID), children: state.directSubtasks(of: item.id))
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let filename = item.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = (filename.isEmpty ? "任务" : String(filename.prefix(64))) + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try markdown.write(to: url, atomically: true, encoding: .utf8) }
        catch { state.errorMessage = error.localizedDescription }
    }

    private func printTask() {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        let width = max(100, info.paperSize.width - info.leftMargin - info.rightMargin)
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        text.isVerticallyResizable = true
        text.string = markdown
        text.font = .systemFont(ofSize: 13)
        text.sizeToFit()
        info.horizontalPagination = .fit
        NSPrintOperation(view: text, printInfo: info).run()
    }
}

private struct MarkdownOutlineNodeView: View {
    let node: MarkdownOutlineNode
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 7) {
                if !node.content.isEmpty {
                    Text(node.content)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.leading, 10)
                }
                ForEach(node.children) { child in
                    MarkdownOutlineNodeView(node: child)
                        .padding(.leading, 10)
                }
            }
            .padding(.top, 5)
        } label: {
            HStack(spacing: 6) {
                Text("#\(node.level)")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ThingsTheme.accentBlue)
                    .frame(width: 20)
                Text(node.title)
                    .font(.system(size: node.level == 1 ? 14.5 : node.level == 2 ? 13.5 : 12.5,
                                  weight: node.level == 1 ? .semibold : .medium))
                    .lineLimit(2)
            }
        }
        .tint(.secondary)
    }
}
