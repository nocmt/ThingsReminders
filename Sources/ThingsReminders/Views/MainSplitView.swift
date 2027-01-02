import AppKit
import SwiftUI
import WidgetKit
import ThingsRemindersCore

struct MainSplitView: View {
    @Bindable var state: AppState
    @State private var aiDraft = ""
    @State private var draggingWidth: CGFloat?
    private var sidebarWidth: CGFloat { draggingWidth ?? state.bridge.sidebarWidth }
    @State private var dragStartWidth: CGFloat?
    @State private var isHoveringDivider = false

    var body: some View {
        ZStack {
            if state.authState == .fullAccess {
                GeometryReader { geometry in
                    let fullPage = state.selectedDestination == .smart(.calendar)
                        || state.selectedDestination == .smart(.matrix)
                        || state.selectedDestination == .smart(.focus)
                    let showLists = state.isSidebarVisible && !fullPage
                    let available = geometry.size.width - 63 - (showLists ? sidebarWidth + 1 : 0)
                    let showDetails = !fullPage && state.selectedDestination != .smart(.trash) && available >= 652 && state.expandedReminderID == nil
                    HStack(spacing: 0) {
                        WorkspaceRail(state: state)
                        Divider().opacity(0.45)
                        if showLists {
                            SidebarView(state: state)
                                .frame(width: sidebarWidth)
                                .clipped()
                            resizeHandle
                        }
                        if state.selectedDestination == .smart(.focus) {
                            FocusPageView(state: state)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            TaskListView(state: state)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        if showDetails {
                            Divider().opacity(0.45)
                            TaskInspector(state: state)
                                .frame(width: min(500, available - 350, available * 0.555))
                        }
                    }
                }
                .ignoresSafeArea(.container, edges: .top)
            } else {
                PermissionView(state: state)
                    .ignoresSafeArea(.container, edges: .top)
            }

            if state.isQuickFindPresented && state.authState == .fullAccess {
                QuickFindOverlay(state: state)
                    .transition(.opacity)
            }

            if state.isWeeklyExportPresented && state.authState == .fullAccess {
                WeeklyExportOverlay(state: state)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeOut(duration: 0.14), value: state.isQuickFindPresented)
        .animation(.easeOut(duration: 0.14), value: state.isWeeklyExportPresented)
        .navigationTitle(state.windowTitle)
        .onOpenURL { url in
            guard url.scheme == "thingsreminders" else { return }
            switch url.host {
            case "add": state.isQuickEntryPresented = true
            case "today": state.selectedDestination = .smart(.today)
            case "focus": state.selectedDestination = .smart(.focus)
            default: Task { await state.openTaskLink(url) }
            }
        }
        .modifier(WidgetPublisher(state: state))
        .focusedSceneValue(\.activeAppState, state)
        .background(ShortcutWindowHost(state: state))
        .sheet(isPresented: $state.showAchievements) {
            AchievementsView(state: state)
        }
        .sheet(item: $state.taskPaste) { plan in
            TaskPasteView(state: state, plan: plan, location: plan.location)
        }
        .sheet(isPresented: $state.isQuickEntryPresented) {
            QuickEntrySheet(state: state)
        }
        .sheet(item: $state.revisionTarget) { item in
            AIEditTaskView(state: state, item: item)
        }
        .sheet(isPresented: $state.isAIAssistantPresented) {
            AIAssistantView(state: state, input: $aiDraft)
        }
        .sheet(isPresented: $state.isTagsManagerPresented) {
            TagsManagerSheet(state: state)
        }
        .sheet(isPresented: $state.isShortcutsHelpPresented) {
            ShortcutsHelpSheet(bridge: state.bridge)
                .dismissOnOutsideClick()
        }
        .sheet(isPresented: $state.isNewListSheetPresented) {
            AddListSheet(state: state)
        }
        .sheet(item: $state.areaBeingEdited) { area in
            AreaEditorSheet(mode: .edit(area)) { newName, colorHex in
                Task { await state.renameArea(from: area.name, to: newName, colorHex: colorHex) }
            }
        }
        .sheet(item: $state.projectListBeingEdited) { proj in
            ProjectEditorSheet(projectList: proj) { newTitle, colorHex in
                Task { await state.renameProject(listID: proj.id, toNewProjectTitle: newTitle, colorHex: colorHex) }
            }
        }
        .sheet(isPresented: $state.isNewProjectSheetPresented) {
            AddListSheet(state: state, parent: state.newProjectAreaName, standalone: state.newProjectAreaName == nil)
        }
        .sheet(isPresented: $state.isThings3ImportPresented) {
            Things3ImportSheet(state: state)
        }
        .alert(
            "合并分组",
            isPresented: Binding(
                get: { state.pendingMergeRequest != nil },
                set: { if !$0 { state.cancelPendingMerge() } }
            ),
            presenting: state.pendingMergeRequest
        ) { req in
            Button("取消", role: .cancel) {
                state.cancelPendingMerge()
            }
            Button("合并并删除「\(req.sourceTitle)」", role: .destructive) {
                Task { await state.confirmPendingMerge() }
            }
        } message: { req in
            Text("将把「\(req.sourceTitle)」中的 \(req.taskCount) 项任务移动到「\(req.targetTitle)」，并删除原清单「\(req.sourceTitle)」。")
        }
        .task(id: state.focusIsRunning || state.breakUntil != nil) {
            while !Task.isCancelled && (state.focusIsRunning || state.breakUntil != nil) {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                state.tickFocus()
            }
        }
        .task {
            await state.bootstrap()
        }
        .onDisappear {
            if isHoveringDivider {
                isHoveringDivider = false
                NSCursor.pop()
            }
        }
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(ThingsTheme.hairline)
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering && !isHoveringDivider {
                            isHoveringDivider = true
                            NSCursor.resizeLeftRight.push()
                        } else if !hovering && isHoveringDivider {
                            isHoveringDivider = false
                            NSCursor.pop()
                        }
                    }
                    .onDisappear {
                        if isHoveringDivider {
                            isHoveringDivider = false
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let base = dragStartWidth ?? sidebarWidth
                                if dragStartWidth == nil {
                                    dragStartWidth = base
                                }
                                draggingWidth = min(320, max(200, base + value.translation.width))
                            }
                            .onEnded { _ in
                                if let draggingWidth { state.bridge.sidebarWidth = draggingWidth }
                                draggingWidth = nil
                                dragStartWidth = nil
                            }
                    )
            )
            .zIndex(1)
    }
}

/// Keep the monitor alive for the native window attachment, including SwiftUI updates.
private struct ShortcutWindowHost: NSViewRepresentable {
    let state: AppState

    func makeNSView(context: Context) -> ShortcutHostView {
        let view = ShortcutHostView()
        view.bind(state)
        return view
    }

    func updateNSView(_ view: ShortcutHostView, context: Context) {
        view.bind(state)
    }

    static func dismantleNSView(_ view: ShortcutHostView, coordinator: ()) {
        view.bind(nil)
    }
}

private final class ShortcutHostView: NSView {
    private weak var state: AppState?
    private var monitor: KeyboardShortcutMonitor?

    func bind(_ newState: AppState?) {
        guard state !== newState else { return }
        monitor?.stop()
        state = newState
        monitor = newState.map(KeyboardShortcutMonitor.init(state:))
        if let window { monitor?.start(for: window) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            monitor?.start(for: window)
        } else {
            monitor?.stop()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct WidgetPublisher: ViewModifier {
    let state: AppState
    @State private var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onChange(of: state.reminders) { _, _ in schedule() }
            .onChange(of: state.lists) { _, _ in schedule() }
            .onChange(of: state.focusSessions) { _, _ in schedule() }
            .onChange(of: state.lastSyncedAt, initial: true) { _, _ in schedule() }
            .onChange(of: state.authState) { _, _ in schedule() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in schedule() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                schedule()
            }
            .onDisappear { pending?.cancel() }
    }

    private func schedule() {
        pending?.cancel()
        pending = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(400))
                guard let url = WidgetSnapshot.location else { return }
                if state.authState == .fullAccess && !state.bridge.hasLoadedSnapshot { return }
                let days = state.authState == .fullAccess ? state.widgetDays() : []
                if try WidgetSnapshot.write(days, at: url) { WidgetCenter.shared.reloadAllTimelines() }
            } catch is CancellationError {
                return
            } catch {
                state.errorMessage = "无法更新桌面小组件：\(error.localizedDescription)"
            }
        }
    }
}
