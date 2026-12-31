import SwiftUI
import ThingsRemindersCore

struct MovePopoverView: View {
    static let width: CGFloat = 230
    let state: AppState
    let ids: [String]
    let onDismiss: () -> Void

    @State private var query = ""
    @State private var highlighted: TaskLocation?
    @State private var expanded: TaskLocation?

    private var current: TaskLocation? {
        let locations = Set(ids.compactMap { state.reminder(for: $0).map { state.taskLocation(for: $0.listID) } })
        return locations.count == 1 ? locations.first : nil
    }

    private var options: [MoveOption] {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows = [MoveOption(id: .unfiled, title: "未分组", icon: "tray", writable: state.primaryInboxList != nil)]
        rows += state.standaloneProjects.map { MoveOption(group: $0) }
        for area in state.areaGroups {
            let writable = area.directList?.allowsContentModifications ?? area.allowsContentModifications
            var folder = MoveOption(id: .list(area.name), title: area.name, icon: "folder", writable: writable)
            if filter.isEmpty && !area.projectLists.isEmpty {
                folder.children = [MoveOption(id: folder.id, title: "未分组", icon: "tray", writable: writable)]
                folder.children += area.projectLists.map { MoveOption(group: $0) }
            }
            rows.append(folder)
            if !filter.isEmpty {
                rows += area.projectLists.map { MoveOption(group: $0, showPath: true) }
            }
        }
        guard !filter.isEmpty else { return rows }
        let tokens = filter.split(whereSeparator: { $0.isWhitespace || $0 == "/" || $0 == "／" })
        return rows.filter { row in
            !tokens.isEmpty && tokens.allSatisfy { row.title.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        let rows = options
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                IMEAwareTextField(text: $query, placeholder: "搜索", font: .systemFont(ofSize: 14),
                                  autoFocus: true, onSubmit: {
                    guard let option = rows.first(where: { $0.id == highlighted }) else { return }
                    if option.children.isEmpty { move(option) } else { expanded = option.id }
                }, onCancel: onDismiss, onMoveUp: {
                    highlighted = MoveOption.next(in: rows, from: highlighted, step: -1)
                }, onMoveDown: {
                    highlighted = MoveOption.next(in: rows, from: highlighted, step: 1)
                })
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("清除搜索")
                }
            }
            .font(.system(size: 15)).padding(.horizontal, 15).frame(height: 44)
            Divider().opacity(0.6)
            if rows.isEmpty {
                Text("未找到清单或分组").foregroundStyle(.secondary).frame(height: 60)
            } else {
                MoveRows(rows: rows, current: current, highlighted: $highlighted,
                         expanded: $expanded, select: move)
            }
        }
        .frame(width: Self.width)
        .background(ThingsTheme.cardBackground)
        .onChange(of: query) { _, value in
            expanded = nil
            highlighted = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : rows.first(where: \.enabled)?.id
        }
        .onExitCommand(perform: onDismiss)
    }

    private func move(_ option: MoveOption) {
        guard option.writable else { return }
        let targets = ids
        let alreadyHere = current == option.id
        expanded = nil
        onDismiss()
        if !alreadyHere {
            Task { await state.moveTasks(targets, to: option.id) }
        }
    }
}

private struct MoveOption: Identifiable {
    let id: TaskLocation
    let title: String
    let icon: String
    let writable: Bool
    var children: [MoveOption] = []
    var enabled: Bool { writable || !children.isEmpty }

    static func next(in rows: [Self], from id: TaskLocation?, step: Int) -> TaskLocation? {
        let choices = rows.filter(\.enabled)
        guard let index = choices.firstIndex(where: { $0.id == id }) else {
            return step > 0 ? choices.first?.id : choices.last?.id
        }
        return choices[min(max(0, index + step), choices.count - 1)].id
    }
}

private extension MoveOption {
    init(group: ReminderList, showPath: Bool = false) {
        self.init(id: .group(group.id), title: showPath ? group.qualifiedDisplayTitle : group.displayTitle,
                  icon: "line.3.horizontal", writable: group.allowsContentModifications)
    }
}

private struct MoveRows: View {
    let rows: [MoveOption]
    let current: TaskLocation?
    @Binding var highlighted: TaskLocation?
    @Binding var expanded: TaskLocation?
    let select: (MoveOption) -> Void
    @State private var hovered: TaskLocation?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(rows) { option in
                        if option.children.isEmpty {
                            row(option)
                        } else {
                            row(option)
                                .popover(isPresented: Binding(get: { expanded == option.id }, set: {
                                    if !$0 && expanded == option.id { expanded = nil }
                                }), arrowEdge: .trailing) {
                                    GroupPicker(rows: option.children, current: current, select: select) {
                                        expanded = nil
                                    }
                                }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(8, rows.count)) * 36)
            .padding(5)
            .onChange(of: highlighted) { _, id in
                // Keyboard focus takes precedence over a stationary pointer.
                hovered = nil
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ option: MoveOption) -> some View {
        let active = option.id == current || option.children.contains { $0.id == current }
        let focused = (expanded ?? hovered ?? highlighted) == option.id
        return Button {
            if option.children.isEmpty { select(option) } else { expanded = option.id }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: option.icon).frame(width: 18)
                Text(option.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if !option.children.isEmpty {
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                } else if !option.enabled {
                    Image(systemName: "lock").foregroundStyle(.secondary)
                } else if active {
                    Image(systemName: "checkmark")
                }
            }
            .font(.system(size: 14.5))
            .foregroundStyle(active ? ThingsTheme.accentBlue : Color.primary)
            .padding(.horizontal, 10).frame(height: 36)
            .background(focused ? ThingsTheme.hoverRowBackground : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!option.enabled)
        .help(option.enabled ? option.title : "\(option.title)（不可写入）")
        .onHover { inside in
            if inside {
                hovered = option.id
                if expanded != option.id { expanded = nil }
            } else if hovered == option.id {
                hovered = nil
            }
        }
        .task(id: hovered == option.id) {
            guard hovered == option.id, !option.children.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
            expanded = option.id
        }
    }
}

private struct GroupPicker: View {
    let rows: [MoveOption]
    let current: TaskLocation?
    let select: (MoveOption) -> Void
    let back: () -> Void
    @State private var highlighted: TaskLocation?
    @FocusState private var focused: Bool

    var body: some View {
        MoveRows(rows: rows, current: current, highlighted: $highlighted, expanded: .constant(nil), select: select)
            .frame(width: MovePopoverView.width)
            .background(ThingsTheme.cardBackground)
            .focusable().focusEffectDisabled().focused($focused)
            .onAppear { focused = true }
            .onMoveCommand { direction in
                switch direction {
                case .left: back()
                case .up: highlighted = MoveOption.next(in: rows, from: highlighted, step: -1)
                case .down: highlighted = MoveOption.next(in: rows, from: highlighted, step: 1)
                default: break
                }
            }
            .onKeyPress(.return) {
                if let option = rows.first(where: { $0.id == highlighted }) { select(option) }
                return .handled
            }
            .onExitCommand(perform: back)
    }
}
