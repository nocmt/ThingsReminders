import AppKit
import SwiftUI
import ThingsRemindersCore

struct WorkspaceRail: View {
    @Bindable var state: AppState
    @State private var lastList: SidebarDestination = .smart(.today)
    @State private var hovered: String?

    private func isList(_ destination: SidebarDestination) -> Bool {
        destination != .smart(.calendar) && destination != .smart(.matrix)
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 38, height: 38).padding(.bottom, 12)
                .accessibilityHidden(true)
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
            railButton("搜索 (⌘F)", "magnifyingglass", active: state.isQuickFindPresented) { state.isQuickFindPresented = true }
            Spacer(minLength: 8)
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
                .foregroundStyle(active ? Color(hex: "#4C74F5") : Color.secondary)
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
                        .frame(width: 29, height: 34).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("添加任务")
                IMEAwareTextField(text: $text, placeholder: "添加任务，按回车创建",
                                  font: .systemFont(ofSize: 14.5), autoFocus: focusRequest != nil,
                                  onSubmit: submit, onCancel: {
                    text = ""
                    NSApp.keyWindow?.makeFirstResponder(nil)
                })
                .id(focusRequest)
                if submitting { ProgressView().controlSize(.small) }
            }
            .padding(.leading, 6).padding(.trailing, 10).frame(height: 39)
            .background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))

            if let date = inferred {
                Button { recognize = false } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                        Text(date.dueDate.formatted(date: .abbreviated, time: date.hasTime ? .shortened : .omitted))
                        Image(systemName: "xmark.circle.fill")
                    }.font(.system(size: 13)).foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.horizontal, 10).frame(height: 28)
                }.buttonStyle(.plain).help("保留原文，取消本次识别")
            }
        }
        .onChange(of: text) { _, value in if value.isEmpty { recognize = true } }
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
        submitting = true
        Task {
            defer { submitting = false }
            if await state.addInlineTask(input, recognize: parse), text == input { text = "" }
        }
    }
}
