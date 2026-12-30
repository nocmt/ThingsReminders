import SwiftUI
import ThingsRemindersCore

struct SelectionTagsPopoverView: View {
    @Bindable var state: AppState
    let onDismiss: () -> Void

    @State private var newTagText = ""

    var body: some View {
        let selectedItems = state.activeSelectedIDs.compactMap { state.reminder(for: $0) }
        let tags = state.allKnownTags

        VStack(alignment: .leading, spacing: 8) {
            Text(selectedItems.count > 1 ? "为 \(selectedItems.count) 项编辑标签" : "标签")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                IMEAwareTextField(
                    text: $newTagText,
                    placeholder: "添加新标签…",
                    font: .systemFont(ofSize: 12.5),
                    isBordered: true,
                    autoFocus: true,
                    onSubmit: {
                        addTag()
                    },
                    onCancel: {
                        onDismiss()
                    }
                )
                Button("添加") {
                    addTag()
                }
                .controlSize(.small)
            }

            if !tags.isEmpty {
                let selectedTagSets = selectedItems.map { Set($0.tags.map { $0.lowercased() }) }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(tags, id: \.self) { tag in
                            let lowerTag = tag.lowercased()
                            let allHave = !selectedTagSets.isEmpty && selectedTagSets.allSatisfy { $0.contains(lowerTag) }
                            let someHave = selectedTagSets.contains { $0.contains(lowerTag) }
                            Button {
                                Task { await state.toggleTagOnSelected(tag) }
                            } label: {
                                HStack {
                                    Text("#\(tag)")
                                        .font(.system(size: 12.5))
                                    Spacer()
                                    if allHave {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(ThingsTheme.accentBlue)
                                    } else if someHave {
                                        Image(systemName: "minus")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 190)
            }
        }
        .padding(12)
        .frame(width: 240)
        .onExitCommand {
            onDismiss()
        }
    }

    private func addTag() {
        let cleaned = NotesCodec.normalizeTags([newTagText])
        guard !cleaned.isEmpty else { return }
        newTagText = ""
        Task {
            for tag in cleaned {
                await state.ensureTagOnSelected(tag)
            }
        }
    }
}

struct TagsManagerSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var editingTag: String?
    @State private var renameDraft = ""
    @State private var tagPendingDelete: String?

    var body: some View {
        let tags = state.allKnownTags
        let tagCounts = state.openTagCounts()

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "tag.fill")
                    .foregroundStyle(ThingsTheme.accentBlue)
                Text("标签管理")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("⌃⌘T")
                    .font(.system(size: 11, weight: .medium).monospaced())
                    .foregroundStyle(.tertiary)
            }

            if tags.isEmpty {
                Text("暂无标签。在任意待办中按 ⇧⌘T 或在备注里写入 #标签 即可创建。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 36)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(tags, id: \.self) { tag in
                            let count = tagCounts[tag.lowercased()] ?? tagCounts[tag] ?? 0
                            HStack(spacing: 10) {
                                if editingTag == tag {
                                    IMEAwareTextField(
                                        text: $renameDraft,
                                        placeholder: "新名称",
                                        font: .systemFont(ofSize: 12.5),
                                        isBordered: true,
                                        autoFocus: true,
                                        selectAllOnFocus: true,
                                        onSubmit: {
                                            let next = renameDraft
                                            editingTag = nil
                                            Task { await state.renameTagGlobally(from: tag, to: next) }
                                        },
                                        onCancel: {
                                            editingTag = nil
                                        }
                                    )
                                    Button("保存") {
                                        let next = renameDraft
                                        editingTag = nil
                                        Task { await state.renameTagGlobally(from: tag, to: next) }
                                    }
                                    .controlSize(.small)
                                    Button("取消") { editingTag = nil }
                                        .controlSize(.small)
                                } else {
                                    Button {
                                        state.selectedDestination = state.bestDestination(forTag: tag)
                                        state.selectedTagFilter = tag
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text("#\(tag)")
                                                .font(.system(size: 13))
                                                .foregroundStyle(.primary)
                                            Text("\(count) 项")
                                                .font(.system(size: 11).monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button("重命名") {
                                        renameDraft = tag
                                        editingTag = tag
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)

                                    Button {
                                        tagPendingDelete = tag
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(ThingsTheme.overdueRed.opacity(0.8))
                                    }
                                    .buttonStyle(.plain)
                                    .help("从所有待办中移除此标签")
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.06)))
                        }
                    }
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 280)
            }

            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderedProminent)
                    .tint(ThingsTheme.accentBlue)
            }
        }
        .padding(20)
        .frame(width: 400)
        .alert(
            "确认删除标签？",
            isPresented: Binding(
                get: { tagPendingDelete != nil },
                set: { if !$0 { tagPendingDelete = nil } }
            ),
            presenting: tagPendingDelete
        ) { tag in
            Button("取消", role: .cancel) {
                tagPendingDelete = nil
            }
            Button("删除", role: .destructive) {
                tagPendingDelete = nil
                Task { await state.deleteTagGlobally(tag) }
            }
        } message: { tag in
            Text("将从所有待办事项及其备注中移除标签「#\(tag)」。")
        }
    }
}
