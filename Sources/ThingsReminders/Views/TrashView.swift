import SwiftUI
import ThingsRemindersCore

struct TrashView: View {
    let state: AppState
    @State private var deleting: TrashEntry?

    var body: some View {
        let entries = state.bridge.trashEntries
        Group {
            if entries.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "trash").font(.system(size: 36, weight: .light)).foregroundStyle(.tertiary)
                    Text("回收站为空").font(.headline)
                    Text("在本应用删除的任务会显示在这里").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text("最近删除 · \(entries.count)")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                            .padding(.vertical, 10)
                        ForEach(entries) { entry in
                            row(entry)
                            Divider().opacity(0.5)
                        }
                    }
                    .padding(.horizontal, 22).padding(.bottom, 28)
                    .frame(maxWidth: 880)
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .alert("彻底删除任务？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { entry in
            Button("取消", role: .cancel) {}
            Button("彻底删除", role: .destructive) { Task { await state.permanentlyDelete(entry) } }
        } message: { entry in
            Text("「\(entry.item.title)」将从 Apple 提醒事项中删除，无法再从这里还原。")
        }
    }

    private func row(_ entry: TrashEntry) -> some View {
        let list = state.list(for: entry.item.listID)
        return HStack(spacing: 12) {
            Circle().fill(Color(hex: list?.colorHex ?? "#888C96")).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.item.title.isEmpty ? "无标题待办" : entry.item.title)
                    .font(.system(size: 15)).lineLimit(2)
                HStack(spacing: 8) {
                    Text(list.map { state.locationTitle(state.taskLocation(for: $0.id)) } ?? "原清单").lineLimit(1).truncationMode(.middle)
                    Text(entry.deletedAt, format: .dateTime.year().month().day().hour().minute())
                        .fixedSize()
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button { Task { await state.restoreFromTrash(entry) } } label: {
                Label("还原", systemImage: "arrow.uturn.backward").frame(minHeight: 24)
            }
            .buttonStyle(.bordered)
            Button { deleting = entry } label: {
                Image(systemName: "trash").font(.system(size: 15))
                    .frame(width: 30, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("彻底删除").accessibilityLabel("彻底删除")
        }
        .padding(.vertical, 13)
        .disabled(state.bridge.pendingTrashIDs.contains(entry.id) || list?.allowsContentModifications == false)
    }
}
