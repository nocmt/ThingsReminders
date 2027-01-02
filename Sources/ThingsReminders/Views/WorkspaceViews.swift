import AppKit
import SwiftUI
import ThingsRemindersCore

struct WorkspaceRail: View {
    @Bindable var state: AppState
    @State private var showingAlerts = false
    @State private var lastList: SidebarDestination = .smart(.today)
    @State private var hovered: String?

    private func isList(_ destination: SidebarDestination) -> Bool {
        destination != .smart(.calendar) && destination != .smart(.matrix) && destination != .smart(.focus)
    }

    var body: some View {
        VStack(spacing: 6) {
            Button { state.showAchievements = true } label: {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "trophy.fill").font(.system(size: 10))
                            .foregroundStyle(.orange).padding(3).background(.background, in: Circle()).offset(x: 4, y: 3)
                    }
            }.buttonStyle(.plain).help("成就与勋章").accessibilityLabel("成就与勋章").padding(.bottom, 12)
            railButton("任务", "checkmark.square.fill", active: isList(state.selectedDestination)) {
                if isList(state.selectedDestination) {
                    state.isSidebarVisible.toggle()
                } else {
                    state.selectedDestination = lastList
                }
            }
            railButton("日历", "calendar", active: state.selectedDestination == .smart(.calendar)) {
                state.selectedDestination = .smart(.calendar)
            }
            railButton("四象限", "square.grid.2x2.fill", active: state.selectedDestination == .smart(.matrix)) {
                state.selectedDestination = .smart(.matrix)
            }
            railButton("番茄专注", "timer", active: state.selectedDestination == .smart(.focus)) {
                state.selectedDestination = .smart(.focus)
            }
            railButton("搜索 (⌘F)", "magnifyingglass", active: state.isQuickFindPresented) { state.isQuickFindPresented = true }
            railButton("AI 助手", "sparkles", active: state.isAIAssistantPresented) {
                state.isAIAssistantPresented = true
            }
            Spacer(minLength: 8)
            railButton("通知中心", "bell", active: showingAlerts) { showingAlerts.toggle() }
                .popover(isPresented: $showingAlerts, arrowEdge: .trailing) {
                    TaskAlerts(state: state) { showingAlerts = false }
                }
            railButton("导出周报", "square.and.arrow.up") { state.isWeeklyExportPresented = true }
            railButton("刷新", "arrow.triangle.2.circlepath") { Task { await state.refresh() } }
                .disabled(state.isLoading)
            railButton("快捷键", "questionmark.circle.fill") { state.isShortcutsHelpPresented = true }
        }
        .padding(.top, 40).padding(.bottom, 19)
        .frame(width: 62).frame(maxHeight: .infinity)
        .background(ThingsTheme.sidebarBackground)
        .onChange(of: state.selectedDestination, initial: true) { _, destination in
            if isList(destination) { lastList = destination }
        }
    }

    private func railButton(_ title: String, _ icon: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 21, weight: .medium))
                .foregroundStyle(active ? ThingsTheme.accentBlue : Color.secondary)
                .frame(width: 42, height: 42)
                .background(hovered == title ? Color.secondary.opacity(0.11) : .clear,
                            in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
        .onHover { over in
            if over { hovered = title } else if hovered == title { hovered = nil }
        }
    }
}

struct InlineTaskEntry: View {
    @Bindable var state: AppState
    @State private var text = ""
    @State private var recognize = true
    @State private var submitting = false
    @State private var focusRequest: UUID?
    @State private var chosenLocation: TaskLocation?
    @State private var isHoveringAdd = false

    private var location: TaskLocation {
        chosenLocation ?? state.entryLocation
    }

    private var entryPlaceholder: String {
        switch state.selectedDestination {
        case .area, .project: return "添加任务"
        case .smart: return "添加任务，按回车创建"
        }
    }

    private var locationPicker: some View {
        Menu {
            locationButton(.unfiled, title: "未分组", enabled: state.primaryInboxList != nil)
            ForEach(state.areaGroups) { area in
                Divider()
                locationButton(.list(area.name), title: area.name, enabled: area.directList?.allowsContentModifications ?? area.allowsContentModifications)
                ForEach(state.visibleGroups(in: area.name)) { child in
                    locationButton(.group(child.id), title: "　" + child.displayTitle, enabled: child.allowsContentModifications)
                }
            }
            if !state.standaloneProjects.isEmpty { Divider() }
            ForEach(state.standaloneProjects) { project in
                locationButton(.group(project.id), title: project.displayTitle, enabled: project.allowsContentModifications)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: location == .unfiled ? "tray" : "folder")
                Text(state.locationTitle(location, compact: true)).lineLimit(1).truncationMode(.head)
                Image(systemName: "chevron.down").font(.system(size: 9))
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .frame(maxWidth: 105, minHeight: 30, alignment: .trailing).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("选择任务清单").help("添加到「\(state.locationTitle(location))」")
    }

    private func locationButton(_ target: TaskLocation, title: String, enabled: Bool) -> some View {
        Button {
            chosenLocation = target
            focus()
        } label: {
            if target == location { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
        .disabled(!enabled)
    }

    private var inferred: TaskDateRecognition? {
        guard recognize, !text.isEmpty else { return nil }
        let context: Date?
        switch state.selectedDestination {
        case .smart(.upcoming): context = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        case .smart(.today), .smart(.week): context = Date()
        default: context = nil
        }
        return TaskDateRecognition.parse(text, contextDay: context)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Button {
                    if text.isEmpty { focus() } else { submit() }
                } label: {
                    Image(systemName: "plus").font(.system(size: 16))
                        .foregroundStyle(text.isEmpty ? Color.secondary : ThingsTheme.accentBlue)
                        .frame(width: 29, height: 34)
                        .background(
                            isHoveringAdd ? ThingsTheme.accentBlue.opacity(text.isEmpty ? 0.06 : 0.10) : Color.clear,
                            in: Circle()
                        )
                        .scaleEffect(isHoveringAdd ? 1.06 : 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加任务")
                .onHover { isHoveringAdd = $0 }
                .animation(ThingsMotion.hover, value: isHoveringAdd)
                IMEAwareTextField(text: $text, placeholder: entryPlaceholder,
                                  font: .systemFont(ofSize: 14.5), autoFocus: focusRequest != nil,
                                  onMultilinePaste: { value in
                    state.taskPaste = TaskPaste(value, location: location, contextDay: state.pasteContext())
                },
                                  onSubmit: submit, onCancel: {
                    text = ""
                    NSApp.keyWindow?.makeFirstResponder(nil)
                })
                .id(focusRequest)
                if submitting { ProgressView().controlSize(.small) } else { locationPicker }
            }
            .padding(.leading, 6).padding(.trailing, 10).frame(height: 39)
            .background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))

            if let date = inferred {
                Button { recognize = false } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                        Text(date.summary).lineLimit(2).help(date.summary)
                        Image(systemName: "xmark.circle.fill")
                    }.font(.system(size: 13)).foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.horizontal, 10).frame(height: 28)
                }.buttonStyle(.plain).help("保留原文，取消本次识别")
            }
        }
        .onChange(of: text) { _, value in if value.isEmpty { recognize = true } }
        .onChange(of: state.selectedDestination) { _, _ in chosenLocation = nil }
        .onChange(of: state.inlineEntryRequest) { _, _ in focus() }
    }

    private func focus() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        focusRequest = UUID()
    }

    private func submit() {
        guard !submitting else { return }
        let input = text
        let parse = recognize
        let target = location
        submitting = true
        Task {
            defer { submitting = false }
            if await state.addInlineTask(input, recognize: parse, location: target), text == input { text = "" }
        }
    }
}
