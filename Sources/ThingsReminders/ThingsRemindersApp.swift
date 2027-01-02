import AppKit
import SwiftUI
import ThingsRemindersCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private struct ActiveAppStateKey: FocusedValueKey {
    typealias Value = AppState
}

extension FocusedValues {
    var activeAppState: AppState? {
        get { self[ActiveAppStateKey.self] }
        set { self[ActiveAppStateKey.self] = newValue }
    }
}

private struct WindowRootView: View {
    @State private var appState: AppState
    private let sharedBridge: SharedAppBridge
    private let windowInstanceID = UUID()

    init(
        sharedStore: EventKitRemindersStore,
        sharedBridge: SharedAppBridge,
        initialDestination: SidebarDestination
    ) {
        self.sharedBridge = sharedBridge
        _appState = State(
            initialValue: AppState(
                store: sharedStore,
                initialDestination: initialDestination,
                bridge: sharedBridge
            )
        )
    }

    var body: some View {
        MainSplitView(state: appState)
            .onAppear {
                appState.visitDays = AchievementSummary.recordVisit(at: Date())
                sharedBridge.activeWindowIDs.insert(windowInstanceID)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                appState.visitDays = AchievementSummary.recordVisit(at: Date())
                sharedBridge.syncPreferences()
            }
            .onDisappear {
                sharedBridge.activeWindowIDs.remove(windowInstanceID)
            }
    }
}

private struct AppCommands: Commands {
    let sharedBridge: SharedAppBridge
    @FocusedValue(\.activeAppState) private var activeState
    @Environment(\.openWindow) private var openWindow

    private var canRunGlobalShortcuts: Bool {
        activeState?.authState == .fullAccess && !(activeState?.isAnyOverlayOrSheetPresented ?? true)
    }

    private var canActOnSelection: Bool {
        canRunGlobalShortcuts && !(activeState?.activeSelectedIDs.isEmpty ?? true)
    }

    private var updateMenuItemTitle: String {
        if let release = sharedBridge.updateState.availableRelease {
            return "发现新版本 v\(release.version)…"
        }
        return "检查更新…"
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Divider()
            Button(updateMenuItemTitle) {
                sharedBridge.onCheckForUpdates?(true)
            }
        }

        CommandGroup(replacing: .undoRedo) {
            Button("撤销") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if canRunGlobalShortcuts, let state = activeState, state.canUndo {
                    Task { await state.undo() }
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(activeState == nil)

            Button("重做") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                } else if canRunGlobalShortcuts, let state = activeState, state.canRedo {
                    Task { await state.redo() }
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(activeState == nil)
        }

        CommandGroup(replacing: .newItem) {
            Button("新建待办事项") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                Task { await state.requestTaskEntry() }
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!canRunGlobalShortcuts || activeState?.selectedDestination == .smart(.trash))

            Button("快速录入…") {
                if canRunGlobalShortcuts, let state = activeState {
                    state.isQuickEntryPresented = true
                } else if activeState == nil {
                    sharedBridge.onRequestGlobalQuickEntry?()
                }
            }
            .disabled(activeState != nil && !canRunGlobalShortcuts)

            Menu("全局快速录入快捷键") {
                Button("打开全局快速录入（\(sharedBridge.globalQuickEntryHotkey.displayShortcut)）") {
                    sharedBridge.onRequestGlobalQuickEntry?()
                }
                Divider()
                ForEach(GlobalQuickEntryHotkey.allCases) { option in
                    Button {
                        sharedBridge.setGlobalQuickEntryHotkey(option)
                    } label: {
                        Text(sharedBridge.globalQuickEntryHotkey == option ? "✓ \(option.menuTitle)" : option.menuTitle)
                    }
                }
                if let err = sharedBridge.globalQuickEntryRegistrationError {
                    Divider()
                    Button(err) {}
                        .disabled(true)
                }
            }

            Button("打开偏好设置文件夹") {
                sharedBridge.syncPreferences()
                NSWorkspace.shared.open(SharedAppBridge.documentsPreferencesURL.deletingLastPathComponent())
            }
            if let error = sharedBridge.preferencesError {
                Button(error) {}.disabled(true)
            }

            Button("按周导出 Markdown…") {
                activeState?.isWeeklyExportPresented = true
            }
            .disabled(!canRunGlobalShortcuts || activeState?.isLoading == true)

            Button("新建窗口") {
                openWindow(id: "main", value: WindowOpenRequest(destination: activeState?.selectedDestination ?? .smart(.today)))
            }

            Divider()

            Button("新建分组…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                switch state.selectedDestination {
                case .area(let areaName):
                    state.newProjectAreaName = areaName
                case .project(let listID):
                    let area = state.projectList(for: listID)?.areaName
                    state.newProjectAreaName = (area?.isEmpty == false) ? area : nil
                case .smart:
                    state.newProjectAreaName = nil
                }
                state.isNewProjectSheetPresented = true
            }
            .disabled(!canRunGlobalShortcuts)

            Button("新建清单…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.isNewListSheetPresented = true
            }
            .disabled(!canRunGlobalShortcuts)

            Button("在当前窗口中同步") {
                guard let state = activeState else { return }
                Task { await state.refresh() }
            }
            .disabled(activeState == nil)

            Divider()

            Button("从 Things 3 导入…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.isThings3ImportPresented = true
            }
            .disabled(!canRunGlobalShortcuts)
        }

        CommandMenu("待办") {
            Button("标记完成 / 重新打开") {
                guard canActOnSelection, let state = activeState,
                      !(NSApp.keyWindow?.firstResponder is NSTextView) else { return }
                Task { await state.toggleCompleteSelected() }
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("标记取消") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.cancelSelected() }
            }
            .disabled(!canActOnSelection)

            Button("复制待办") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.duplicateSelected() }
            }
            .disabled(!canActOnSelection)

            Button("转换为分组") {
                guard canActOnSelection, let state = activeState, state.activeSelectedIDs.count == 1 else { return }
                Task { await state.convertSelectedToProject() }
            }
            .disabled(!canActOnSelection || activeState?.activeSelectedIDs.count != 1)

            Button("添加子任务…") {
                guard canActOnSelection, let state = activeState else { return }
                state.requestAddSubtaskToSelected()
            }
            .disabled(!canActOnSelection)

            Button("移出为独立任务") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.detachSelectedFromParent() }
            }
            .disabled(!canActOnSelection)

            Divider()

            Button("上移排序") {
                guard canActOnSelection, let state = activeState else { return }
                state.moveSelectedOrder(delta: -1)
            }
            .disabled(!canActOnSelection)

            Button("下移排序") {
                guard canActOnSelection, let state = activeState else { return }
                state.moveSelectedOrder(delta: 1)
            }
            .disabled(!canActOnSelection)

            Menu("优先级") {
                Button("高") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.high) }
                }
                .disabled(!canActOnSelection)

                Button("中") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.medium) }
                }
                .disabled(!canActOnSelection)

                Button("低") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.low) }
                }
                .disabled(!canActOnSelection)

                Button("无") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.none) }
                }
                .disabled(!canActOnSelection)
            }

            Divider()

            Button("编辑标签…") {
                guard canActOnSelection, let state = activeState else { return }
                state.isTagsPopoverForSelectionPresented = true
            }
            .disabled(!canActOnSelection)

            Button("移动到…") {
                guard canActOnSelection, let state = activeState else { return }
                state.isMovePopoverForSelectionPresented = true
            }
            .disabled(!canActOnSelection)

            Button("显示所在清单") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.showSelectedInParentList()
            }
            .disabled(!canRunGlobalShortcuts || activeState?.selectedReminderID == nil)

            Divider()

            // Only the window monitor handles deletion outside text editors.
            Button("删除待办事项") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.deleteSelected() }
            }
            .disabled(!canActOnSelection)
        }

        CommandMenu("时间") {
            Button("安排时间…") {
                guard canActOnSelection, let state = activeState else { return }
                state.focusDeadlineInWhenPopover = false
                state.focusRecurrenceInWhenPopover = false
                state.isWhenPopoverForSelectionPresented = true
            }
            .disabled(!canActOnSelection)

            Button("截止日期…") {
                guard canActOnSelection, let state = activeState else { return }
                state.focusRecurrenceInWhenPopover = false
                state.focusDeadlineInWhenPopover = true
                state.isWhenPopoverForSelectionPresented = true
            }
            .disabled(!canActOnSelection)

            Divider()

            Button("今天") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedToday() }
            }
            .disabled(!canActOnSelection)

            Button("今晚") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedEvening() }
            }
            .disabled(!canActOnSelection)

            Button("随时") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedAnytime() }
            }
            .disabled(!canActOnSelection)

            Button("某天") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedSomeday() }
            }
            .disabled(!canActOnSelection)

            Divider()

            Button("设置重复…") {
                guard canActOnSelection, let state = activeState else { return }
                state.focusDeadlineInWhenPopover = false
                state.focusRecurrenceInWhenPopover = true
                state.isWhenPopoverForSelectionPresented = true
            }
            .disabled(!canActOnSelection)
        }

        CommandMenu("前往") {
            Button("最近7天") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.week)
            }
            .disabled(!canRunGlobalShortcuts)

            Button("今天") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.today)
            }
            .disabled(!canRunGlobalShortcuts)

            Button("计划") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.upcoming)
            }
            .disabled(!canRunGlobalShortcuts)

            Button("随时") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.anytime)
            }
            .disabled(!canRunGlobalShortcuts)

            ForEach([SmartList.logbook, .trash]) { destination in
                Button(destination.title) {
                    guard canRunGlobalShortcuts else { return }
                    activeState?.selectedDestination = .smart(destination)
                }
                .disabled(!canRunGlobalShortcuts)
            }

            Button("日历") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.calendar)
            }
            .disabled(!canRunGlobalShortcuts)

            Button("四象限") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.matrix)
            }
            .disabled(!canRunGlobalShortcuts)

            Divider()

            Button("快速查找…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isQuickFindPresented = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("跳转导航…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isQuickNavigation = true
                activeState?.isQuickFindPresented = true
            }
            .disabled(!canRunGlobalShortcuts)

            Button("返回上一视图") {
                guard canRunGlobalShortcuts else { return }
                activeState?.goBack()
            }
            .disabled(!canRunGlobalShortcuts || !(activeState?.canGoBack ?? false))

            Button("前进") {
                guard canRunGlobalShortcuts else { return }
                activeState?.goForward()
            }
            .disabled(!canRunGlobalShortcuts || !(activeState?.canGoForward ?? false))
        }

        CommandMenu("视图") {
            Button((activeState?.isSidebarVisible ?? true) ? "隐藏边栏" : "显示边栏") {
                guard canRunGlobalShortcuts else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    activeState?.isSidebarVisible.toggle()
                }
            }
            .disabled(!canRunGlobalShortcuts)

            Button((activeState?.showCompletedInUserList ?? false) ? "隐藏已完成项" : "显示已完成项") {
                guard canRunGlobalShortcuts else { return }
                activeState?.showCompletedInUserList.toggle()
            }
            .disabled(!canRunGlobalShortcuts)

            Divider()

            Button("标签管理…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isTagsManagerPresented = true
            }
            .disabled(!canRunGlobalShortcuts)
        }

        CommandGroup(replacing: .help) {
            Button("常用快捷键…") {
                activeState?.isShortcutsHelpPresented = true
            }

            Divider()

            Button(updateMenuItemTitle) {
                sharedBridge.onCheckForUpdates?(true)
            }

            Button("前往 GitHub 发布页") {
                NSWorkspace.shared.open(AppUpdateService.releasesPageURL)
            }
        }
    }
}

@main
struct ThingsRemindersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let sharedStore: EventKitRemindersStore
    private let sharedBridge: SharedAppBridge
    private let dockBadgeController: DockBadgeController
    private let globalQuickEntryController: GlobalQuickEntryController
    private let appUpdateController: AppUpdateController

    init() {
        let store = EventKitRemindersStore()
        let bridge = SharedAppBridge(preferencesURL: SharedAppBridge.documentsPreferencesURL)
        let controller = DockBadgeController(store: store, bridge: bridge)
        let quickEntryController = GlobalQuickEntryController(store: store, bridge: bridge)
        let updateController = AppUpdateController(bridge: bridge)
        self.sharedStore = store
        self.sharedBridge = bridge
        self.dockBadgeController = controller
        self.globalQuickEntryController = quickEntryController
        self.appUpdateController = updateController
        controller.start()
        quickEntryController.start()
        updateController.start()
    }

    var body: some Scene {
        WindowGroup("ThingsReminders", id: "main", for: WindowOpenRequest.self) { $request in
            WindowRootView(
                sharedStore: sharedStore,
                sharedBridge: sharedBridge,
                initialDestination: request.destination
            )
            .frame(minWidth: 760, minHeight: 500)
            .tint(ThingsTheme.accentBlue)
        } defaultValue: {
            WindowOpenRequest(destination: .smart(.today))
        }
        .defaultSize(width: 1125, height: 768)
        .windowStyle(.hiddenTitleBar)
        .commands {
            AppCommands(sharedBridge: sharedBridge)
        }
        Settings {
            TabView {
                TaskDefaultsView(bridge: sharedBridge).tabItem { Label("任务", systemImage: "checkmark.circle") }
                AISettingsView().tabItem { Label("AI 助手", systemImage: "sparkles") }
            }.frame(width: 530, height: 540)
        }
    }
}
