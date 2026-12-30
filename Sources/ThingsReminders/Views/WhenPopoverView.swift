import SwiftUI
import ThingsRemindersCore

struct WhenPopoverView: View {
    private enum ScheduleMode: Equatable {
        case unscheduled
        case scheduled
        case someday
    }

    private enum RecurrencePreset: String, CaseIterable, Identifiable {
        case none
        case daily
        case weekdays
        case weekly
        case biweekly
        case monthly
        case yearly
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .none: return "不重复"
            case .daily: return "每天"
            case .weekdays: return "每个工作日"
            case .weekly: return "每周"
            case .biweekly: return "每两周"
            case .monthly: return "每月"
            case .yearly: return "每年"
            case .custom: return "自定义…"
            }
        }

        static func from(rule: RecurrenceRule?) -> RecurrencePreset {
            guard let rule, !rule.isEffectivelyNone else { return .none }
            if rule.end != .never { return .custom }
            switch rule.frequency {
            case .none: return .none
            case .daily: return rule.interval == 1 ? .daily : .custom
            case .weekly:
                if rule.interval == 1 && rule.weekdays == RecurrenceWeekday.weekdaysOnly {
                    return .weekdays
                }
                if rule.interval == 1 && rule.weekdays.isEmpty {
                    return .weekly
                }
                if rule.interval == 2 && rule.weekdays.isEmpty {
                    return .biweekly
                }
                return .custom
            case .monthly: return rule.interval == 1 ? .monthly : .custom
            case .yearly: return rule.interval == 1 ? .yearly : .custom
            }
        }
    }

    private enum RecurrenceEndMode: String, CaseIterable, Identifiable {
        case never
        case onDate
        case afterCount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .never: return "永不"
            case .onDate: return "截止日期"
            case .afterCount: return "重复次数"
            }
        }
    }

    let item: ReminderItem
    let initialFocusRecurrence: Bool
    let initialFocusDeadline: Bool
    let onApply: (Date?, Bool, Date?, Bool, Bool, RecurrenceRule?) -> Void
    let onDismiss: () -> Void

    @State private var scheduleMode: ScheduleMode
    @State private var selectedDate: Date
    @State private var isEvening: Bool
    @State private var includeTime: Bool
    @State private var timeValue: Date
    @State private var includeDeadline: Bool
    @State private var deadlineDate: Date

    @State private var recurrencePreset: RecurrencePreset
    @State private var recurrenceFrequency: RecurrenceFrequency
    @State private var recurrenceInterval: Int
    @State private var recurrenceWeekdays: Set<RecurrenceWeekday>
    @State private var recurrenceEndMode: RecurrenceEndMode
    @State private var recurrenceEndDate: Date
    @State private var recurrenceEndCount: Int

    private static let summaryDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private static let summaryTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let quickTimePresets: [(label: String, hour: Int, minute: Int)] = [
        ("09:00", 9, 0),
        ("14:00", 14, 0),
        ("18:00", 18, 0),
        ("20:00", 20, 0),
    ]

    init(
        item: ReminderItem,
        initialFocusRecurrence: Bool = false,
        initialFocusDeadline: Bool = false,
        onApply: @escaping (Date?, Bool, Date?, Bool, Bool, RecurrenceRule?) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.item = item
        self.initialFocusRecurrence = initialFocusRecurrence
        self.initialFocusDeadline = initialFocusDeadline
        self.onApply = onApply
        self.onDismiss = onDismiss

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let initialMode: ScheduleMode
        if item.isSomeday {
            initialMode = .someday
        } else if item.effectiveScheduleDate != nil {
            initialMode = .scheduled
        } else {
            initialMode = .unscheduled
        }

        let baseDate = item.effectiveScheduleDate ?? todayStart
        _scheduleMode = State(initialValue: initialMode)
        _selectedDate = State(initialValue: cal.startOfDay(for: baseDate))
        _isEvening = State(initialValue: item.hasEveningTag && cal.isDateInToday(baseDate))
        _includeTime = State(initialValue: item.hasDueTime && item.dueDate != nil)
        _timeValue = State(
            initialValue: (item.hasDueTime ? item.dueDate : nil) ?? Self.defaultReminderTime(on: baseDate)
        )
        _includeDeadline = State(initialValue: item.deadlineDate != nil || initialFocusDeadline)
        _deadlineDate = State(
            initialValue: item.deadlineDate ?? item.effectiveScheduleDate ?? todayStart
        )

        let existingRule = item.recurrenceRule
        let preset = RecurrencePreset.from(rule: existingRule)
        _recurrencePreset = State(initialValue: preset)
        let initialFreq: RecurrenceFrequency
        if let f = existingRule?.frequency, f != RecurrenceFrequency.none {
            initialFreq = f
        } else {
            initialFreq = .weekly
        }
        _recurrenceFrequency = State(initialValue: initialFreq)
        _recurrenceInterval = State(initialValue: max(1, existingRule?.interval ?? 1))
        _recurrenceWeekdays = State(initialValue: Set(existingRule?.weekdays ?? []))

        let defaultEndDate = cal.date(byAdding: .month, value: 1, to: cal.startOfDay(for: baseDate)) ?? todayStart
        switch existingRule?.end ?? .never {
        case .never:
            _recurrenceEndMode = State(initialValue: .never)
            _recurrenceEndDate = State(initialValue: defaultEndDate)
            _recurrenceEndCount = State(initialValue: 10)
        case .onDate(let endDate):
            _recurrenceEndMode = State(initialValue: .onDate)
            _recurrenceEndDate = State(initialValue: cal.startOfDay(for: endDate))
            _recurrenceEndCount = State(initialValue: 10)
        case .afterCount(let count):
            _recurrenceEndMode = State(initialValue: .afterCount)
            _recurrenceEndDate = State(initialValue: defaultEndDate)
            _recurrenceEndCount = State(initialValue: max(1, count))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            pinnedHeader

            Divider().opacity(0.6)

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        quickScheduleGrid

                        calendarCard

                        timeCard

                        deadlineCard
                            .id("deadline-section")

                        recurrenceCard
                            .id("recurrence-section")
                    }
                    .padding(12)
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 470)
                .onAppear {
                    if initialFocusDeadline {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                proxy.scrollTo("deadline-section", anchor: .center)
                            }
                        }
                    } else if initialFocusRecurrence {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                proxy.scrollTo("recurrence-section", anchor: .center)
                            }
                        }
                    }
                }
            }

            Divider().opacity(0.6)

            pinnedFooter
        }
        .frame(width: 320)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Header & Footer

    private var pinnedHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("安排时间")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if scheduleMode == .scheduled && currentRecurrenceRule != nil {
                    Image(systemName: "repeat")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(ThingsTheme.accentBlue)
                }
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(summaryTint)
                    .frame(width: 6, height: 6)
                Text(liveSummaryText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var pinnedFooter: some View {
        HStack {
            if hasExistingOrDraftMetadata {
                Button("清除全部") {
                    onApply(nil, false, nil, false, false, nil)
                    onDismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(ThingsTheme.overdueRed)
            }

            Spacer()

            Button("取消") {
                onDismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button("应用") {
                commit()
            }
            .buttonStyle(.borderedProminent)
            .tint(ThingsTheme.accentBlue)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Quick Schedule Grid

    private var quickScheduleGrid: some View {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let tomorrowStart = cal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: todayStart) ?? todayStart

        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                quickPill(
                    title: "今天",
                    icon: "star.fill",
                    color: ThingsTheme.todayYellow,
                    isActive: scheduleMode == .scheduled && !isEvening && cal.isDate(selectedDate, inSameDayAs: todayStart)
                ) {
                    selectQuickDate(todayStart, evening: false)
                }

                quickPill(
                    title: "今晚",
                    icon: "moon.fill",
                    color: ThingsTheme.eveningTint,
                    isActive: scheduleMode == .scheduled && isEvening && cal.isDate(selectedDate, inSameDayAs: todayStart)
                ) {
                    selectQuickDate(todayStart, evening: true)
                }

                quickPill(
                    title: "明天",
                    icon: "sunrise.fill",
                    color: Color(hex: "#FF8C32"),
                    isActive: scheduleMode == .scheduled && cal.isDate(selectedDate, inSameDayAs: tomorrowStart)
                ) {
                    selectQuickDate(tomorrowStart, evening: false)
                }
            }

            HStack(spacing: 6) {
                quickPill(
                    title: "下周",
                    icon: "calendar",
                    color: Color(hex: "#EB4D3D"),
                    isActive: scheduleMode == .scheduled && cal.isDate(selectedDate, inSameDayAs: nextWeekStart)
                ) {
                    selectQuickDate(nextWeekStart, evening: false)
                }

                quickPill(
                    title: "随时",
                    icon: "square.stack.3d.up",
                    color: Color(hex: "#2D9F93"),
                    isActive: scheduleMode == .unscheduled
                ) {
                    scheduleMode = .unscheduled
                    isEvening = false
                    includeTime = false
                    recurrencePreset = .none
                }

                quickPill(
                    title: "某天",
                    icon: "archivebox.fill",
                    color: ThingsTheme.somedaySand,
                    isActive: scheduleMode == .someday
                ) {
                    scheduleMode = .someday
                    isEvening = false
                    includeTime = false
                    recurrencePreset = .none
                }
            }
        }
    }

    private func quickPill(
        title: String,
        icon: String,
        color: Color,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isActive ? ThingsTheme.accentBlue : color)
                Text(title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? ThingsTheme.accentBlue : .primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isActive ? ThingsTheme.accentBlue.opacity(0.13) : Color.secondary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isActive ? ThingsTheme.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Calendar Card

    private var calendarCard: some View {
        let dateBinding = Binding<Date>(
            get: { selectedDate },
            set: { newDate in
                let cal = Calendar.current
                let day = cal.startOfDay(for: newDate)
                selectedDate = day
                scheduleMode = .scheduled
                if !cal.isDateInToday(day) {
                    isEvening = false
                }
                if recurrenceEndMode == .onDate && recurrenceEndDate < day {
                    recurrenceEndDate = day
                }
            }
        )

        return DatePicker("", selection: dateBinding, displayedComponents: [.date])
            .datePickerStyle(.graphical)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.secondary.opacity(0.05))
            )
            .opacity(scheduleMode == .scheduled ? 1.0 : 0.72)
    }

    // MARK: - Time Card

    private var timeCard: some View {
        let timeToggleBinding = Binding<Bool>(
            get: { includeTime },
            set: { enabled in
                includeTime = enabled
                if enabled && scheduleMode != .scheduled {
                    scheduleMode = .scheduled
                }
                if enabled && isEvening {
                    let cal = Calendar.current
                    let hour = cal.component(.hour, from: timeValue)
                    if hour < 18 {
                        var comps = cal.dateComponents([.year, .month, .day], from: selectedDate)
                        comps.hour = 20
                        comps.minute = 0
                        timeValue = cal.date(from: comps) ?? timeValue
                    }
                }
            }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("提醒时间", systemImage: "clock")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                if includeTime {
                    DatePicker("", selection: $timeValue, displayedComponents: [.hourAndMinute])
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 78)
                }
                Toggle("", isOn: timeToggleBinding)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }

            if includeTime {
                HStack(spacing: 6) {
                    ForEach(Self.quickTimePresets, id: \.label) { preset in
                        let cal = Calendar.current
                        let isSelectedTime = cal.component(.hour, from: timeValue) == preset.hour
                            && cal.component(.minute, from: timeValue) == preset.minute
                        Button(preset.label) {
                            var comps = cal.dateComponents([.year, .month, .day], from: selectedDate)
                            comps.hour = preset.hour
                            comps.minute = preset.minute
                            timeValue = cal.date(from: comps) ?? timeValue
                            if scheduleMode != .scheduled {
                                scheduleMode = .scheduled
                            }
                            if cal.isDateInToday(selectedDate) {
                                isEvening = preset.hour >= 18
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: isSelectedTime ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(isSelectedTime ? ThingsTheme.accentBlue : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelectedTime ? ThingsTheme.accentBlue.opacity(0.14) : Color.secondary.opacity(0.08))
                        )
                    }
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.secondary.opacity(0.05))
        )
    }

    // MARK: - Deadline Card

    private var deadlineCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("截止日期", systemImage: "flag.fill")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                if includeDeadline {
                    DatePicker("", selection: $deadlineDate, displayedComponents: [.date])
                        .labelsHidden()
                        .controlSize(.small)
                }
                Toggle("", isOn: $includeDeadline)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }
            if includeDeadline && scheduleMode == .unscheduled {
                Text("仅设置截止日期，不自动安排到今天")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(initialFocusDeadline ? ThingsTheme.accentBlue.opacity(0.10) : Color.secondary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(initialFocusDeadline ? ThingsTheme.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }

    // MARK: - Recurrence Card

    private var recurrenceCard: some View {
        let presetBinding = Binding<RecurrencePreset>(
            get: { recurrencePreset },
            set: { applyRecurrencePreset($0) }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("重复事项", systemImage: "repeat")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Picker("", selection: presetBinding) {
                    ForEach(RecurrencePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 128)
            }

            if let activeRule = currentRecurrenceRule {
                Divider().opacity(0.45)

                if scheduleMode == .scheduled {
                    Text("从 \(formattedDate(selectedDate)) 开始重复（同步至 Apple 提醒事项）")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }

                // Interval + Frequency
                HStack(spacing: 6) {
                    Text("每")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Stepper(value: $recurrenceInterval, in: 1...99) {
                        Text("\(recurrenceInterval)")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .frame(minWidth: 22, alignment: .trailing)
                    }
                    .controlSize(.small)
                    .onChange(of: recurrenceInterval) { _, _ in
                        syncPresetWithCustomFields()
                    }

                    Picker("", selection: $recurrenceFrequency) {
                        ForEach(RecurrenceFrequency.allCases.filter { $0 != .none }) { freq in
                            Text(freq.unitName).tag(freq)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 72)
                    .onChange(of: recurrenceFrequency) { _, newFreq in
                        if newFreq != .weekly {
                            recurrenceWeekdays.removeAll()
                        }
                        syncPresetWithCustomFields()
                    }
                    Spacer()
                }

                // Weekly weekday selector (Monday-first)
                if recurrenceFrequency == .weekly {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            ForEach(RecurrenceWeekday.mondayFirstOrder) { day in
                                let isOn = recurrenceWeekdays.contains(day)
                                Button {
                                    if isOn {
                                        recurrenceWeekdays.remove(day)
                                    } else {
                                        recurrenceWeekdays.insert(day)
                                    }
                                    syncPresetWithCustomFields()
                                } label: {
                                    Text(day.shortName)
                                        .font(.system(size: 11, weight: isOn ? .semibold : .regular))
                                        .foregroundStyle(isOn ? .white : .secondary)
                                        .frame(width: 28, height: 26)
                                        .background(
                                            Circle()
                                                .fill(isOn ? ThingsTheme.accentBlue : Color.secondary.opacity(0.11))
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(day.fullName)
                            }
                            Spacer(minLength: 0)
                        }

                        if recurrenceWeekdays.isEmpty {
                            Text("不勾选则按排期当日星期重复")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                // End condition
                HStack(spacing: 6) {
                    Text("结束")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $recurrenceEndMode) {
                        ForEach(RecurrenceEndMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 88)
                    .onChange(of: recurrenceEndMode) { _, newMode in
                        if newMode == .onDate && recurrenceEndDate < selectedDate {
                            recurrenceEndDate = Calendar.current.date(byAdding: .month, value: 1, to: selectedDate) ?? selectedDate
                        }
                        syncPresetWithCustomFields()
                    }

                    Spacer(minLength: 0)

                    if recurrenceEndMode == .onDate {
                        DatePicker(
                            "",
                            selection: $recurrenceEndDate,
                            in: selectedDate...,
                            displayedComponents: [.date]
                        )
                        .labelsHidden()
                        .controlSize(.small)
                    } else if recurrenceEndMode == .afterCount {
                        Stepper(value: $recurrenceEndCount, in: 1...999) {
                            Text("共 \(recurrenceEndCount) 次")
                                .font(.system(size: 11).monospacedDigit())
                        }
                        .controlSize(.small)
                    }
                }

                // Live rule summary
                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                    Text(activeRule.displayDescription)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(2)
                }
                .foregroundStyle(ThingsTheme.accentBlue)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(ThingsTheme.accentBlue.opacity(0.09))
                )
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(initialFocusRecurrence ? ThingsTheme.accentBlue.opacity(0.10) : Color.secondary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(initialFocusRecurrence ? ThingsTheme.accentBlue.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private var hasExistingOrDraftMetadata: Bool {
        item.dueDate != nil
            || item.deadlineDate != nil
            || item.isSomeday
            || item.hasEveningTag
            || item.recurrenceRule != nil
            || scheduleMode != .unscheduled
            || includeDeadline
            || currentRecurrenceRule != nil
    }

    private var currentRecurrenceRule: RecurrenceRule? {
        guard recurrencePreset != .none else { return nil }
        let cal = Calendar.current
        let end: RecurrenceEnd
        switch recurrenceEndMode {
        case .never:
            end = .never
        case .onDate:
            let clamped = max(cal.startOfDay(for: selectedDate), cal.startOfDay(for: recurrenceEndDate))
            end = .onDate(clamped)
        case .afterCount:
            end = .afterCount(max(1, recurrenceEndCount))
        }
        let freq = (recurrenceFrequency == .none) ? .weekly : recurrenceFrequency
        return RecurrenceRule(
            frequency: freq,
            interval: max(1, recurrenceInterval),
            weekdays: freq == .weekly ? Array(recurrenceWeekdays) : [],
            end: end,
            calendar: cal
        )
    }

    private var summaryTint: Color {
        switch scheduleMode {
        case .unscheduled:
            return includeDeadline ? .orange : Color(hex: "#2D9F93")
        case .someday:
            return ThingsTheme.somedaySand
        case .scheduled:
            return isEvening ? ThingsTheme.eveningTint : ThingsTheme.accentBlue
        }
    }

    private var liveSummaryText: String {
        var parts: [String] = []
        switch scheduleMode {
        case .unscheduled:
            parts.append("无排期（随时）")
        case .someday:
            parts.append("某天")
        case .scheduled:
            var datePart = isEvening ? "今晚" : formattedDate(selectedDate)
            if includeTime {
                datePart += " \(Self.summaryTimeFormatter.string(from: timeValue))"
            }
            parts.append(datePart)
            if let rule = currentRecurrenceRule {
                parts.append(rule.displayDescription)
            }
        }
        if includeDeadline {
            parts.append("截止 \(formattedDate(deadlineDate))")
        }
        return parts.joined(separator: " · ")
    }

    private func formattedDate(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInTomorrow(date) { return "明天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        return Self.summaryDateFormatter.string(from: date)
    }

    private func selectQuickDate(_ date: Date, evening: Bool) {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        selectedDate = day
        scheduleMode = .scheduled
        isEvening = evening
        if evening && includeTime {
            var comps = cal.dateComponents([.year, .month, .day], from: day)
            let timeComps = cal.dateComponents([.hour, .minute], from: timeValue)
            comps.hour = max(18, timeComps.hour ?? 20)
            comps.minute = timeComps.minute ?? 0
            timeValue = cal.date(from: comps) ?? timeValue
        }
        if recurrenceEndMode == .onDate && recurrenceEndDate < day {
            recurrenceEndDate = day
        }
    }

    private func applyRecurrencePreset(_ preset: RecurrencePreset) {
        recurrencePreset = preset
        guard preset != .none else {
            return
        }
        if scheduleMode != .scheduled {
            scheduleMode = .scheduled
        }
        switch preset {
        case .none:
            break
        case .daily:
            recurrenceFrequency = .daily
            recurrenceInterval = 1
            recurrenceWeekdays.removeAll()
            recurrenceEndMode = .never
        case .weekdays:
            recurrenceFrequency = .weekly
            recurrenceInterval = 1
            recurrenceWeekdays = Set(RecurrenceWeekday.weekdaysOnly)
            recurrenceEndMode = .never
        case .weekly:
            recurrenceFrequency = .weekly
            recurrenceInterval = 1
            recurrenceWeekdays.removeAll()
            recurrenceEndMode = .never
        case .biweekly:
            recurrenceFrequency = .weekly
            recurrenceInterval = 2
            recurrenceWeekdays.removeAll()
            recurrenceEndMode = .never
        case .monthly:
            recurrenceFrequency = .monthly
            recurrenceInterval = 1
            recurrenceWeekdays.removeAll()
            recurrenceEndMode = .never
        case .yearly:
            recurrenceFrequency = .yearly
            recurrenceInterval = 1
            recurrenceWeekdays.removeAll()
            recurrenceEndMode = .never
        case .custom:
            if recurrenceFrequency == .none {
                recurrenceFrequency = .weekly
            }
        }
    }

    private func syncPresetWithCustomFields() {
        guard recurrencePreset != .none else { return }
        recurrencePreset = RecurrencePreset.from(rule: currentRecurrenceRule)
    }

    private func commit() {
        let cal = Calendar.current
        let resolvedDeadline: Date? = includeDeadline ? cal.startOfDay(for: deadlineDate) : nil

        switch scheduleMode {
        case .someday:
            onApply(nil, false, resolvedDeadline, false, true, nil)
        case .unscheduled:
            onApply(nil, false, resolvedDeadline, false, false, nil)
        case .scheduled:
            let combined: Date
            if includeTime {
                var dayComps = cal.dateComponents([.year, .month, .day], from: selectedDate)
                let timeComps = cal.dateComponents([.hour, .minute], from: timeValue)
                dayComps.hour = timeComps.hour
                dayComps.minute = timeComps.minute
                combined = cal.date(from: dayComps) ?? selectedDate
            } else {
                combined = cal.startOfDay(for: selectedDate)
            }
            let finalEvening: Bool
            if includeTime {
                finalEvening = cal.isDateInToday(combined) && cal.component(.hour, from: combined) >= 18
            } else {
                finalEvening = isEvening && cal.isDateInToday(combined)
            }
            onApply(combined, includeTime, resolvedDeadline, finalEvening, false, currentRecurrenceRule)
        }
        onDismiss()
    }

    private static func defaultReminderTime(on date: Date = Date()) -> Date {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        comps.hour = 9
        comps.minute = 0
        return cal.date(from: comps) ?? date
    }
}
