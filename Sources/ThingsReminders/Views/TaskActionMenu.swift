import AppKit
import SwiftUI
import ThingsRemindersCore

/// Resolve each live row in the same coordinate space as the window's event
/// monitor. Row identity must not depend on hover events or recycled NSViews.
struct TaskMenuAnchor: ViewModifier {
    let id: String

    func body(content: Content) -> some View {
        content.anchorPreference(key: TaskRowBounds.self, value: .bounds) { [id: $0] }
    }
}

private struct TaskRowBounds: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

extension View {
    func taskMenus(state: AppState) -> some View {
        backgroundPreferenceValue(TaskRowBounds.self) { anchors in
            GeometryReader { proxy in
                TaskMenuSurface(state: state, rows: anchors.mapValues { proxy[$0] })
            }
        }
    }
}

private struct TaskMenuSurface: NSViewRepresentable {
    let state: AppState
    let rows: [String: CGRect]

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.state = state
        view.rows = rows
    }

    final class Surface: NSView {
        weak var state: AppState?
        var rows: [String: CGRect] = [:]
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                      let state = self.state, !state.isAnyOverlayOrSheetPresented,
                      state.expandedReminderID == nil else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard self.visibleRect.contains(point),
                      let id = self.rows.first(where: { $0.value.contains(point) })?.key,
                      state.reminder(for: id) != nil else { return event }
                window.makeFirstResponder(nil)
                if !state.isSelected(id) { state.selectSingle(id: id) }
                let rect = NSRect(origin: point, size: NSSize(width: 1, height: 1))
                TaskMenuPresenter.show(state: state, id: id, rect: rect, anchor: self)
                return nil
            }
        }
    }
}

@MainActor
private final class TaskMenuPresenter: NSObject, NSPopoverDelegate {
    private static var current: TaskMenuPresenter?
    private let panel = NSPopover()
    private weak var state: AppState?

    static func show(state: AppState, id: String, rect: NSRect, anchor: NSView) {
        current?.panel.close()
        let presenter = TaskMenuPresenter()
        presenter.state = state
        let panel = presenter.panel
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = presenter
        let host = NSHostingController(rootView: TaskActionMenu(state: state, id: id) { [weak panel] in
            panel?.close()
        })
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        panel.contentSize = host.view.fittingSize
        current = presenter
        state.isRowPopoverPresented = true
        panel.show(relativeTo: rect, of: anchor, preferredEdge: .maxX)
        if !panel.isShown { presenter.finish() }
    }

    func popoverDidClose(_ notification: Notification) { finish() }

    private func finish() {
        if Self.current === self {
            state?.isRowPopoverPresented = false
            Self.current = nil
        }
    }
}

struct TaskActionMenu: View {
    enum Page: String { case main, date, scope, clock, move, tags, priority, focus, more }
    @Bindable var state: AppState
    let id: String
    var initialPage: Page = .main
    var back: (() -> Void)? = nil
    let close: () -> Void
    @State private var page: Page?
    @State private var occurrenceChange: QuickSchedule?
    @State private var tag = ""
    @State private var hovering = ""
    @State private var flyout: Page?
    @State private var hoverTask: Task<Void, Never>?
    @State private var manualTime = Date()
    @State private var dirtyTime = false
    @State private var clockIDs: [String] = []

    private var active: Page { page ?? initialPage }
    private var ids: [String] {
        let selected = state.activeSelectedIDs
        return selected.contains(id) ? selected : [id]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let item = state.reminder(for: id), state.isSelected(id) {
                if active != .main && active != .move {
                    action("返回", "chevron.left") {
                        if dirtyTime { saveClock() }
                        else if initialPage == active { (back ?? close)() }
                        else { page = .main }
                    }
                }
                if ids.contains(where: { state.list(for: state.reminder(for: $0)?.listID ?? "")?.allowsContentModifications != true }) {
                    Label("所选清单为只读", systemImage: "lock").padding(10)
                    action("复制任务标题", "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.title, forType: .string)
                        close()
                    }
                } else {
                    actions(item)
                }
            }
        }
        .padding(active == .move ? 0 : 10)
        .frame(width: menuWidth)
        .background(ThingsTheme.cardBackground)
        .onExitCommand { dirtyTime = false; close() }
        .onDisappear {
            hoverTask?.cancel()
            if dirtyTime { commitTime() }
        }
    }

    @ViewBuilder
    private func actions(_ item: ReminderItem) -> some View {
        switch active {
        case .main:
            dates(item)
            priorities(item)
            Divider().padding(.vertical, 3)
            if ids.count == 1, item.advancingOccurrence() != nil {
                action("跳过本次", "forward.end") {
                    close()
                    Task { await state.advanceOccurrence(id: id) }
                }
            }
            action("时间", "clock", value: timeText(item)) { page = .clock }
            action(item.isCompleted ? "重新打开" : "标记完成", "checkmark.circle") {
                close()
                Task { await state.toggleCompleteSelected() }
            }
            action(item.isPinned ? "取消置顶" : "置顶", "pin") {
                close()
                Task { await state.toggleTagOnSelected(ReminderItem.pinTag) }
            }
            submenu("移动到", "folder", .move)
            submenu("标签", "tag", .tags)
            if ids.count == 1, TaskAttachmentClipboard.containsScreenshot {
                action("粘贴截图", "photo.on.rectangle", value: "⌘V") {
                    do {
                        try TaskAttachmentClipboard.pasteScreenshot(to: item.stableLinkID)
                        state.errorMessage = nil
                    } catch {
                        state.errorMessage = error.localizedDescription
                    }
                    close()
                }
            }
            submenu("开始专注", "timer", .focus)
            Divider().padding(.vertical, 3)
            action("创建副本", "square.on.square") { close(); Task { await state.duplicateSelected() } }
            if !item.isCompleted {
                action("放弃", "xmark.square") { close(); Task { await state.cancelSelected() } }
            }
            action("更多操作", "ellipsis.circle", value: "›") { page = .more }
            action("删除", "trash", danger: true) { close(); Task { await state.deleteSelected() } }
        case .scope:
            if let change = occurrenceChange {
                action("仅修改本次", "calendar") {
                    close()
                    Task { await state.advanceOccurrence(id: id, movingCurrentTo: change) }
                }
                action("修改本次及以后", "repeat") {
                    close()
                    Task { await state.applyQuickSchedule(change, ids: [id]) }
                }
            }
        case .date:
            TaskDateEditor(
                item: item,
                onApply: { schedule($0) },
                onClear: { schedule(.clear) },
                onEditTime: { page = .clock },
                onOpenMore: {
                    close()
                    DispatchQueue.main.async { state.isWhenPopoverForSelectionPresented = true }
                }
            )
            .id(item.id)
        case .clock:
            clock(item)
        case .priority:
            priorities(item)
        case .tags:
            tags(item)
        case .focus:
            action("开始番茄专注", "timer") {
                close()
                state.startFocus(taskID: id, mode: .pomodoro)
            }
            action("开始正计时", "stopwatch") {
                close()
                state.startFocus(taskID: id, mode: .stopwatch)
            }
        case .move:
            MovePopoverView(state: state, ids: ids, onDismiss: close)
        case .more:
            action("AI 整理任务", "sparkles") { close(); state.revisionTarget = item }
            action("展开编辑", "pencil") { close(); state.expandedReminderID = id }
            action("添加子任务", "plus.square") { close(); state.requestAddSubtaskToSelected() }
            if item.isSubtask {
                action("查看父任务", "arrow.turn.up.left") { close(); state.navigateToParent(of: id) }
                action("移出为独立任务", "arrow.up.forward.square") { close(); Task { await state.detachSelectedFromParent() } }
            }
            action("复制任务标题", "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.title, forType: .string)
                close()
            }
            action("复制任务链接", "link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.taskLink, forType: .string)
                close()
            }
            action("转换为分组", "folder.badge.plus") { close(); Task { await state.convertSelectedToProject() } }
        }
    }

    private func submenu(_ title: String, _ icon: String, _ destination: Page) -> some View {
        action(title, icon, value: "›") { flyout = destination }
            .onHover { inside in
                if inside {
                    hoverTask?.cancel()
                    hoverTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(200))
                        guard !Task.isCancelled, hovering == title else { return }
                        flyout = destination
                    }
                }
            }
            .popover(isPresented: Binding(get: { flyout == destination }, set: {
                if !$0 && flyout == destination { flyout = nil }
            }), arrowEdge: .trailing) {
                TaskActionMenu(state: state, id: id, initialPage: destination, back: { flyout = nil }) {
                    flyout = nil
                    close()
                }
            }
    }

    private func timeText(_ item: ReminderItem) -> String {
        if let range = item.scheduleRange() {
            if item.hasDueTime {
                let start = range.start.formatted(date: .omitted, time: .shortened)
                let end = range.end.formatted(date: .omitted, time: .shortened)
                return "\(start)–\(end)"
            }
            return "全天"
        }
        guard let date = item.effectiveScheduleDate else { return "未设置" }
        return item.hasDueTime ? date.formatted(date: .omitted, time: .shortened) : "全天"
    }

    private var menuWidth: CGFloat {
        switch active {
        case .move: return MovePopoverView.width
        case .date: return 372
        case .main: return 316
        default: return 278
        }
    }

    private func action(_ title: String, _ symbol: String, value: String = "", danger: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 20)
                Text(title).lineLimit(1)
                Spacer(minLength: 3)
                Text(value).foregroundStyle(.secondary).font(.system(size: 14))
            }
            .font(.system(size: 15)).padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 37)
            .foregroundStyle(danger ? ThingsTheme.overdueRed : Color.primary)
            .background(hovering == title ? ThingsTheme.hoverRowBackground : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over in
            if over { hovering = title } else if hovering == title { hovering = "" }
        }
    }

    private func tile(_ text: String, _ icon: String, tint: Color = .primary, titleTint: Color = .primary,
                      selected: Bool = false,
                      perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(tint)
                Text(text).font(.system(size: 12.5)).foregroundStyle(titleTint).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? ThingsTheme.accentBlue.opacity(0.14) : hovering == text ? ThingsTheme.hoverRowBackground : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .onHover { over in
            if over { hovering = text } else if hovering == text { hovering = "" }
        }
    }

    private func dates(_ item: ReminderItem) -> some View {
        let cal = Calendar.current
        let now = Date()
        let canClear = item.effectiveScheduleDate != nil && !item.isRecurring
        return VStack(alignment: .leading, spacing: 3) {
            Text(ids.count > 1 ? "日期 · 已选 \(ids.count) 项" : "日期")
                .font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 9)
            HStack(spacing: 3) {
                ForEach([0, 1, 7], id: \.self) { offset in
                    if let day = cal.date(byAdding: .day, value: offset, to: now) {
                        tile(offset == 0 ? "今天" : offset == 1 ? "明天" : "七天后",
                             offset == 0 ? "sun.max" : offset == 1 ? "sunrise" : "calendar.badge.plus",
                             selected: item.effectiveScheduleDate.map { cal.isDate(day, inSameDayAs: $0) } ?? false) {
                            schedule(.day(day))
                        }
                    }
                }
                tile("自定义", "calendar") { page = .date }
                tile("清除日期", "calendar.badge.minus",
                     tint: canClear ? ThingsTheme.overdueRed : .secondary,
                     titleTint: canClear ? ThingsTheme.overdueRed : .secondary) {
                    schedule(.clear)
                }
                .disabled(!canClear)
                .help(item.isRecurring ? "请先取消重复规则，再清除日期" : "清除任务日期")
            }
        }
    }

    private func priorities(_ item: ReminderItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("优先级").font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 9)
            HStack(spacing: 3) {
                ForEach(MatrixSection.order) { p in
                    tile(p.displayName, p == .none ? "flag" : "flag.fill",
                         tint: p == .high ? ThingsTheme.overdueRed : p == .medium ? .orange : p == .low ? ThingsTheme.accentBlue : .secondary,
                         selected: item.priority == p) {
                        close()
                        Task { await state.setPriorityOnSelected(p) }
                    }
                }
            }
        }.padding(.top, 5)
    }

    private func schedule(_ change: QuickSchedule) {
        if ids.count == 1, let current = state.reminder(for: id), current.advancingOccurrence() != nil,
           let changed = change.applying(to: current), changed.dueDate != current.dueDate {
            dirtyTime = false
            occurrenceChange = change
            page = .scope
            return
        }
        let targets = ids
        dirtyTime = false
        close()
        Task { await state.applyQuickSchedule(change, ids: targets) }
    }

    private func commitTime() {
        dirtyTime = false
        let cal = Calendar.current
        let change = QuickSchedule.time(hour: cal.component(.hour, from: manualTime), minute: cal.component(.minute, from: manualTime))
        let targets = clockIDs
        Task { await state.applyQuickSchedule(change, ids: targets) }
    }

    private func saveClock() {
        let cal = Calendar.current
        schedule(.time(hour: cal.component(.hour, from: manualTime), minute: cal.component(.minute, from: manualTime)))
    }

    private func clock(_ item: ReminderItem) -> some View {
        VStack(spacing: 8) {
            DatePicker("自定义时间", selection: Binding(get: { manualTime }, set: {
                manualTime = $0
                dirtyTime = true
            }), displayedComponents: .hourAndMinute)
            .controlSize(.large)
            .onAppear {
                manualTime = item.hasDueTime ? item.effectiveScheduleDate ?? Date() : Date()
                clockIDs = ids
            }
            if item.isRecurring && dirtyTime {
                Button("选择修改范围…") { saveClock() }.buttonStyle(.borderedProminent)
            } else {
                Text("改完后点外部保存，Esc 取消").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            ForEach([9, 12, 15, 18, 20], id: \.self) { hour in
                action(String(format: "%02d:00", hour), hour >= 18 ? "moon" : "clock") {
                    schedule(.time(hour: hour, minute: 0))
                }
            }
            action("改为全天", "sun.max") { schedule(.allDay) }.disabled(item.effectiveScheduleDate == nil)
        }
    }

    private func tags(_ item: ReminderItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IMEAwareTextField(text: $tag, placeholder: "搜索标签，回车添加", font: .systemFont(ofSize: 15),
                              isBordered: true, autoFocus: true, onSubmit: {
                let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return }
                close()
                Task { await state.ensureTagOnSelected(value) }
            })
            let matches = state.allKnownTags.filter { tag.isEmpty || $0.localizedCaseInsensitiveContains(tag) }
            ScrollView {
                LazyVStack {
                    ForEach(matches, id: \.self) { name in
                        action(name, item.displayTags.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) ? "checkmark" : "tag") {
                            close()
                            Task { await state.toggleTagOnSelected(name) }
                        }
                    }
                }
            }
            .frame(height: matches.isEmpty ? 100 : 190)
            .overlay {
                if matches.isEmpty {
                    Label(tag.isEmpty ? "暂无标签" : "回车创建标签", systemImage: "tag")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
