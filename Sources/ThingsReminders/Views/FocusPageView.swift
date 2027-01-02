import SwiftUI
import ThingsRemindersCore

struct FocusPageView: View {
    @Bindable var state: AppState
    @State private var showingCycle = false
    @AppStorage("focusShortBreak") private var shortBreak = 5
    @AppStorage("focusLongBreak") private var longBreak = 15
    @AppStorage("focusAutoContinue") private var autoContinue = false
    @AppStorage("focusCycle") private var cycle = 4
    @State private var statsPeriod = 0
    @State private var byList = false
    @State private var statsOffset = 0
    @State private var isDurationEditorPresented = false
    @State private var durationDraftMinutes = 25

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    private var availableTasks: [ReminderItem] {
        state.allReminders()
    }

    var body: some View {
        HStack(spacing: 0) {
            focusStage
            Divider().opacity(0.55)
            overview
                .frame(width: 390)
                .background(ThingsTheme.sidebarBackground)
        }
        .background(ThingsTheme.canvasBackground)
        .onAppear {
            if state.focusTaskID == nil, let selected = state.selectedReminderID, state.reminder(for: selected) != nil {
                state.setFocusTask(id: selected)
            }
        }
        .alert(
            "本次专注不会记录",
            isPresented: Binding(
                get: { state.showsShortFocusWarning },
                set: { if !$0 { state.dismissShortFocusWarning() } }
            )
        ) {
            Button("知道了") {
                state.dismissShortFocusWarning()
            }
        } message: {
            Text("不足 5 分钟的专注不会保存到专注记录（此提示只会显示一次）")
        }
    }

    private var focusStage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("番茄专注")
                    .font(.system(size: 23, weight: .bold))
                Spacer()
                Button { showingCycle.toggle() } label: { Image(systemName: "slider.horizontal.3") }
                    .buttonStyle(.plain).help("休息与连续专注")
                    .popover(isPresented: $showingCycle) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("休息与连续专注").font(.headline)
                            Stepper("短休息 \(shortBreak) 分钟", value: $shortBreak, in: 1...30)
                            Stepper("长休息 \(longBreak) 分钟", value: $longBreak, in: 1...60)
                            Stepper("每 \(cycle) 个番茄长休息", value: $cycle, in: 2...12)
                            Toggle("休息后自动开始下一轮", isOn: $autoContinue)
                        }.padding(18).frame(width: 260)
                    }
                FocusModeSwitcher(
                    selection: modeBinding,
                    isEnabled: state.focusSessionStartedAt == nil && state.breakUntil == nil
                )
            }
            .padding(.horizontal, 28)
            .frame(height: 68)

            Spacer(minLength: 12)

            if let until = state.breakUntil {
                Text(state.completedInCycle == 0 ? "长休息" : "短休息").font(.title3)
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    Text(Self.formatDuration(max(0, until.timeIntervalSince(tick.date))))
                        .font(.system(size: 50, weight: .semibold).monospacedDigit())
                        .frame(width: 278, height: 278)
                        .overlay(Circle().stroke(Color.mint.opacity(0.6), lineWidth: 9))
                }.padding(.vertical, 30)
                Button {
                    let id = state.nextFocusTaskID
                    state.skipBreak()
                    if let id { state.setFocusTask(id: id) }
                } label: {
                    Text("跳过休息").frame(width: 150, height: 42)
                }.buttonStyle(FocusOutlineButtonStyle())
            } else {
            taskSelector
                .padding(.bottom, 20)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let elapsed = state.focusElapsed(at: context.date)
                timerDial(elapsed: elapsed)
            }

            controls
                .padding(.top, 28)

            }
            Spacer(minLength: 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var modeBinding: Binding<FocusTimerMode> {
        Binding(
            get: { state.focusMode },
            set: { newValue in
                guard state.focusSessionStartedAt == nil, state.breakUntil == nil else { return }
                isDurationEditorPresented = false
                state.focusMode = newValue
            }
        )
    }

    private var taskSelector: some View {
        Menu {
            if availableTasks.isEmpty {
                Text("没有可专注的待办任务")
            } else {
                ForEach(availableTasks) { item in
                    Button {
                        state.setFocusTask(id: item.id)
                    } label: {
                        Text(item.title.isEmpty ? "无标题待办" : item.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "target")
                    .font(.system(size: 13, weight: .medium))
                Text(state.focusTaskTitle.isEmpty ? "选择一个任务开始专注" : state.focusTaskTitle)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(state.focusTaskTitle.isEmpty ? Color.secondary : Color.primary)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(Color.secondary.opacity(0.08), in: Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .disabled(state.focusSessionStartedAt != nil)
        .help(state.focusTaskID == nil ? "选择要专注的任务" : "当前专注任务")
    }

    private func timerDial(elapsed: TimeInterval) -> some View {
        let target = max(1, state.focusTargetDuration)
        let progress = min(1, max(0, elapsed / target))
        let displaySeconds: TimeInterval = state.focusMode == .pomodoro
            ? max(0, state.focusTargetDuration - elapsed)
            : elapsed
        return ZStack {
            Circle()
                .fill(Color.secondary.opacity(0.025))
                .frame(width: 318, height: 318)
            if state.focusMode == .pomodoro {
                Circle()
                    .stroke(Color.secondary.opacity(0.16), lineWidth: 10)
                    .frame(width: 278, height: 278)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ThingsTheme.accentBlue, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 278, height: 278)
                    .animation(.linear(duration: 0.25), value: progress)
            } else {
                ZStack {
                    ForEach(0..<60, id: \.self) { tick in
                        let tickOpacity = FocusStopwatchDial.opacity(for: tick, elapsed: elapsed)
                        Capsule()
                            .fill(tickOpacity > 0
                                  ? ThingsTheme.accentBlue.opacity(tickOpacity)
                                  : Color.secondary.opacity(0.18))
                            .frame(width: 2, height: tick.isMultiple(of: 5) ? 12 : 8)
                            .offset(y: -138)
                            .rotationEffect(.degrees(Double(tick) * 6))
                    }
                }
                .frame(width: 300, height: 300)
                .animation(.easeOut(duration: 0.32),
                           value: FocusStopwatchDial.elapsedSecond(for: elapsed))
            }
            timerText(displaySeconds)
        }
    }

    @ViewBuilder
    private func timerText(_ displaySeconds: TimeInterval) -> some View {
        let label = Text(Self.formatDuration(displaySeconds))
            .font(.system(size: 50, weight: .semibold).monospacedDigit())
            .contentTransition(.numericText())
        if canEditPomodoroDuration {
            Button {
                durationDraftMinutes = state.focusPomodoroMinutes
                isDurationEditorPresented = true
            } label: {
                label
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("设置番茄时长")
            .accessibilityLabel("番茄时长 \(state.focusPomodoroMinutes) 分钟，点击修改")
            .popover(isPresented: $isDurationEditorPresented, arrowEdge: .bottom) {
                FocusDurationEditor(
                    minutes: $durationDraftMinutes,
                    onCancel: { isDurationEditorPresented = false },
                    onConfirm: {
                        state.focusPomodoroMinutes = durationDraftMinutes
                        isDurationEditorPresented = false
                    }
                )
            }
        } else {
            label
        }
    }

    private var canEditPomodoroDuration: Bool {
        state.focusMode == .pomodoro
            && !state.focusIsRunning
            && state.focusSessionStartedAt == nil
    }

    @ViewBuilder
    private var controls: some View {
        if state.focusSessionStartedAt == nil {
            Button {
                guard let task = availableTasks.first(where: { $0.id == state.focusTaskID }) ?? availableTasks.first else { return }
                state.setFocusTask(id: task.id)
                state.startFocus(taskID: task.id, mode: state.focusMode)
            } label: {
                Text("开始")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 150, height: 42)
            }
            .buttonStyle(FocusOutlineButtonStyle())
            .disabled(availableTasks.isEmpty)
        } else {
            if state.focusIsRunning {
                Button {
                    state.pauseFocus()
                } label: {
                    Text("暂停")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 150, height: 42)
                }
                .buttonStyle(FocusOutlineButtonStyle())
            } else {
                VStack(spacing: 10) {
                    Button {
                        state.resumeFocus()
                    } label: {
                        Text("继续")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 150, height: 42)
                    }
                    .buttonStyle(FocusOutlineButtonStyle())

                    Button {
                        state.finishFocus()
                    } label: {
                        Text("结束")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 150, height: 42)
                    }
                    .buttonStyle(FocusTextButtonStyle())
                }
            }
        }
    }

    private var overview: some View {
        let now = Date()
        let today = state.focusTodaySummary(now: now)
        let days = Dictionary(grouping: state.focusSessions.sorted { $0.endedAt > $1.endedAt }) { session in
            Calendar.current.startOfDay(for: session.endedAt)
        }
        let orderedDays = days.keys.sorted(by: >)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(state.focusTaskTitle.isEmpty ? "概览" : state.focusTaskTitle)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(height: 68)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        metricCard("今日番茄", value: "\(today.pomodoroCount)")
                        metricCard("今日专注时长", value: Self.formatSummaryDuration(today.duration))
                        metricCard("总番茄", value: "\(state.focusTotalPomodoroCount)")
                        metricCard("总专注时长", value: Self.formatSummaryDuration(state.focusTotalDuration))
                    }

                    statistics
                    HStack {
                        Text("专注记录")
                            .font(.system(size: 16, weight: .semibold))
                        Spacer()
                        Text("\(state.focusSessions.count)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if orderedDays.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "timer")
                                .font(.system(size: 28, weight: .light))
                            Text("还没有专注记录")
                                .font(.system(size: 13.5))
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                    } else {
                        ForEach(orderedDays, id: \.self) { day in
                            VStack(alignment: .leading, spacing: 9) {
                                Text(Self.dayFormatter.string(from: day))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(days[day] ?? []) { session in
                                    sessionRow(session)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
            .appScrollBarStyle(.slimOverlay)
        }
    }

    private var statistics: some View {
        let cal = CalendarGridHelper.mondayFirstCalendar()
        let unit: Calendar.Component = statsPeriod == 0 ? .weekOfYear : .month
        let day = cal.date(byAdding: unit, value: statsOffset, to: Date()) ?? Date()
        let period = cal.dateInterval(of: unit, for: day)
        let sessions = state.focusSessions.filter { session in
            guard let period else { return false }
            return session.endedAt >= period.start && session.endedAt < period.end
        }
        let groups = Dictionary(grouping: sessions) { session in
            if byList { return session.listID ?? state.reminder(for: session.taskID)?.listID ?? "" }
            return session.taskID ?? session.taskTitle
        }
        let rows = groups.map { key, records in
            let name = byList ? state.list(for: key)?.qualifiedDisplayTitle ?? records.first?.listTitle ?? "未分类"
                              : state.reminder(for: key)?.title ?? records.first?.taskTitle ?? "未命名"
            return (id: key, name: name, duration: records.reduce(0) { $0 + $1.duration })
        }.sorted { $0.duration > $1.duration }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("时间分布").font(.headline)
                Spacer()
                Picker("分组", selection: $byList) {
                    Text("任务").tag(false)
                    Text("清单").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 112)
                Picker("周期", selection: $statsPeriod) {
                    Text("周").tag(0)
                    Text("月").tag(1)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 78)
                    .onChange(of: statsPeriod) { _, _ in statsOffset = 0 }
            }
            if let period {
                HStack {
                    Button { statsOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    Text(period.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                         period.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))
                    Button { statsOffset += 1 } label: { Image(systemName: "chevron.right") }.disabled(statsOffset == 0)
                    Spacer()
                    Text(Self.formatSummaryDuration(rows.reduce(0) { $0 + $1.duration }))
                }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(rows, id: \.id) { row in
                VStack(spacing: 4) {
                    HStack {
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text(Self.formatSummaryDuration(row.duration)).monospacedDigit()
                    }
                    ProgressView(value: row.duration, total: max(1, rows.first?.duration ?? 1))
                }.font(.callout)
            }
            if rows.isEmpty { Text("此时段暂无记录").foregroundStyle(.secondary) }
        }
    }

    private func metricCard(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func sessionRow(_ session: FocusSession) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: session.mode == .pomodoro ? "timer" : "stopwatch")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ThingsTheme.accentBlue)
                .frame(width: 24, height: 24)
                .background(ThingsTheme.accentBlue.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(session.taskTitle.isEmpty ? "未关联任务" : session.taskTitle)
                    .font(.system(size: 13.5, weight: .medium))
                    .lineLimit(2)
                Text("\(Self.timeFormatter.string(from: session.startedAt)) - \(Self.timeFormatter.string(from: session.endedAt))")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(Self.formatSummaryDuration(session.duration))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private static func formatSummaryDuration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes >= 60 {
            let hours = minutes / 60
            let remaining = minutes % 60
            return remaining == 0 ? "\(hours) h" : "\(hours) h \(remaining) m"
        }
        return "\(minutes) m"
    }
}

private struct FocusModeSwitcher: View {
    @Binding var selection: FocusTimerMode
    let isEnabled: Bool
    @Namespace private var selectionNamespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FocusTimerMode.allCases) { mode in
                Button {
                    guard isEnabled else { return }
                    withAnimation(ThingsMotion.selection) {
                        selection = mode
                    }
                } label: {
                    Text(mode.title)
                        .font(.system(size: 13.5, weight: selection == mode ? .semibold : .medium))
                        .foregroundStyle(selection == mode ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selection == mode {
                                Capsule()
                                    .fill(ThingsTheme.cardBackground)
                                    .shadow(color: Color.black.opacity(0.10), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "focus-mode-selection", in: selectionNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(width: 220, height: 38)
        .background(Color.secondary.opacity(0.10), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.secondary.opacity(0.08), lineWidth: 1)
        }
        .opacity(isEnabled ? 1 : 0.58)
        .animation(ThingsMotion.selection, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("计时模式")
    }
}

private struct FocusDurationEditor: View {
    @Binding var minutes: Int
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                TextField("", value: $minutes, format: .number)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                    .padding(.horizontal, 10)
                    .frame(width: 86, height: 32)
                    .background(
                        Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.14), lineWidth: 1)
                    }
                Stepper("", value: $minutes, in: 1...180)
                    .labelsHidden()
                Text("分钟")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Text("取消")
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                }
                .buttonStyle(.bordered)
                Button(action: {
                    minutes = min(180, max(1, minutes))
                    onConfirm()
                }) {
                    Text("确定")
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
            }
        }
        .padding(14)
        .frame(width: 270)
        .background(ThingsTheme.cardBackground)
    }
}

private struct FocusOutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(
                ThingsTheme.accentBlue.opacity(
                    isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.42
                )
            )
            .background(
                ThingsTheme.accentBlue.opacity(configuration.isPressed ? 0.08 : 0),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        ThingsTheme.accentBlue.opacity(isEnabled ? 0.82 : 0.32),
                        lineWidth: 1
                    )
            }
    }
}

private struct FocusTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(
                Color(red: 1, green: 0, blue: 0)
                    .opacity(configuration.isPressed ? 0.68 : 1)
            )
            .contentShape(Rectangle())
    }
}
