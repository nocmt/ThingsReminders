import SwiftUI
import ThingsRemindersCore

struct TaskDateEditor: View {
    private enum RangeField: Hashable {
        case startDate
        case startTime
        case endDate
        case endTime
    }

    enum Mode: String, CaseIterable, Identifiable {
        case date
        case range

        var id: String { rawValue }

        var title: String {
            switch self {
            case .date: return "日期"
            case .range: return "时间段"
            }
        }
    }

    let item: ReminderItem
    let onApply: (QuickSchedule) -> Void
    let onClear: () -> Void
    let onEditTime: () -> Void
    let onOpenMore: () -> Void

    @State private var mode: Mode = .date
    @State private var selectedDate: Date
    @State private var displayedMonth: Date
    @State private var rangeStartDate: Date
    @State private var rangeStartTime: Date
    @State private var rangeEndDate: Date
    @State private var rangeEndTime: Date
    @State private var rangeAllDay: Bool
    @State private var chosenAlerts: [Int]?
    @State private var pickingAlerts = false
    @State private var customMinutes = 20
    @State private var hoveringRow = ""
    @State private var activeRangeField: RangeField?

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/MM/dd"
        return formatter
    }()

    init(
        item: ReminderItem,
        onApply: @escaping (QuickSchedule) -> Void,
        onClear: @escaping () -> Void,
        onEditTime: @escaping () -> Void,
        onOpenMore: @escaping () -> Void
    ) {
        self.item = item
        self.onApply = onApply
        self.onClear = onClear
        self.onEditTime = onEditTime
        self.onOpenMore = onOpenMore

        let cal = Calendar.current
        let now = Date()
        let base = item.effectiveScheduleDate ?? now
        let existingRange = item.scheduleRange(calendar: cal)

        let initialStart: Date
        let initialEnd: Date
        let initialAllDay: Bool
        if let existingRange {
            initialStart = existingRange.start
            initialEnd = existingRange.end
            initialAllDay = !item.hasDueTime
        } else if let due = item.dueDate {
            if item.hasDueTime {
                initialStart = due
                initialEnd = cal.date(byAdding: .hour, value: 1, to: due) ?? due
                initialAllDay = false
            } else {
                initialStart = Self.date(on: due, hour: 9, minute: 0, calendar: cal)
                initialEnd = Self.date(on: due, hour: 10, minute: 0, calendar: cal)
                initialAllDay = true
            }
        } else if item.startDate != nil {
            initialStart = Self.date(on: base, hour: 9, minute: 0, calendar: cal)
            initialEnd = Self.date(on: base, hour: 10, minute: 0, calendar: cal)
            initialAllDay = true
        } else {
            initialStart = Self.date(on: now, hour: 9, minute: 0, calendar: cal)
            initialEnd = Self.date(on: now, hour: 10, minute: 0, calendar: cal)
            initialAllDay = false
        }

        _selectedDate = State(initialValue: cal.startOfDay(for: base))
        _displayedMonth = State(initialValue: CalendarGridHelper.startOfMonth(for: base, calendar: cal))
        _rangeStartDate = State(initialValue: cal.startOfDay(for: initialStart))
        _rangeStartTime = State(initialValue: Self.minutePrecision(initialStart, calendar: cal))
        _rangeEndDate = State(initialValue: cal.startOfDay(for: initialEnd))
        _rangeEndTime = State(initialValue: Self.minutePrecision(initialEnd, calendar: cal))
        _rangeAllDay = State(initialValue: initialAllDay)
    }

    var body: some View {
        VStack(spacing: 14) {
            modePicker

            Group {
                if mode == .date {
                    dateContent
                } else {
                    rangeContent
                }
            }
            .transition(.opacity)

            Divider().opacity(0.55)

            footer
        }
        .animation(.easeOut(duration: 0.16), value: mode)
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases) { option in
                Button {
                    mode = option
                    activeRangeField = nil
                } label: {
                    Text(option.title)
                        .font(.system(size: 14, weight: mode == option ? .semibold : .medium))
                        .foregroundStyle(mode == option ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            mode == option ? Color.secondary.opacity(0.19) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var dateContent: some View {
        VStack(spacing: 12) {
            calendarHeader
            weekdayHeader

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(CalendarGridHelper.monthGridDays(for: displayedMonth, calendar: calendar), id: \.self) { day in
                    dayButton(day)
                }
            }

            Divider().opacity(0.45)

            editorRow(title: "时间", icon: "clock", value: currentTimeText) {
                if item.scheduleRange(calendar: calendar) != nil {
                    mode = .range
                } else {
                    onEditTime()
                }
            }
            if item.hasDueTime { alertRow }
            editorRow(title: "重复与截止日期", icon: "repeat", value: item.recurrenceRule?.baseDisplayName ?? "") {
                onOpenMore()
            }
        }
    }

    private var calendarHeader: some View {
        HStack(spacing: 8) {
            Text(Self.monthFormatter.string(from: displayedMonth))
                .font(.system(size: 17, weight: .semibold))
            Spacer()
            Button("今天") {
                let today = Date()
                selectedDate = calendar.startOfDay(for: today)
                displayedMonth = CalendarGridHelper.startOfMonth(for: today, calendar: calendar)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ThingsTheme.accentBlue)
            .frame(minWidth: 38, minHeight: 30)
            monthButton("上个月", icon: "chevron.left", delta: -1)
            monthButton("下个月", icon: "chevron.right", delta: 1)
        }
    }

    private func monthButton(_ title: String, icon: String, delta: Int) -> some View {
        Button {
            if let month = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
                displayedMonth = CalendarGridHelper.startOfMonth(for: month, calendar: calendar)
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(title)
        .accessibilityLabel(title)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 3) {
            ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { weekday in
                Text(weekday)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(day)
        let inMonth = calendar.component(.month, from: day) == calendar.component(.month, from: displayedMonth)
            && calendar.component(.year, from: day) == calendar.component(.year, from: displayedMonth)
        let dayNumber = calendar.component(.day, from: day)

        return Button {
            selectedDate = calendar.startOfDay(for: day)
            displayedMonth = CalendarGridHelper.startOfMonth(for: day, calendar: calendar)
        } label: {
            Text(String(dayNumber))
                .font(.system(size: 15, weight: isSelected ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isSelected ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.42)))
                .frame(width: 40, height: 40)
                .background(isSelected ? ThingsTheme.accentBlue : Color.clear, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(isToday && !isSelected ? ThingsTheme.accentBlue.opacity(0.72) : Color.clear,
                                      lineWidth: 1.5)
                        .padding(2)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(calendar.component(.month, from: day))月\(dayNumber)日")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func editorRow(title: String, icon: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 20)
                Text(title).font(.system(size: 14.5))
                Spacer(minLength: 6)
                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(hoveringRow == title ? ThingsTheme.hoverRowBackground : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveringRow = title } else if hoveringRow == title { hoveringRow = "" }
        }
    }

    private var rangeContent: some View {
        VStack(spacing: 12) {
            VStack(spacing: 11) {
                rangeRow(title: "开始", dateField: .startDate, timeField: .startTime,
                         date: startDateBinding, time: startTimeBinding, showsTime: !rangeAllDay)
                rangeRow(title: "结束", dateField: .endDate, timeField: .endTime,
                         date: $rangeEndDate, time: endTimeBinding, showsTime: !rangeAllDay)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 8) {
                Label("全天", systemImage: "sun.max")
                    .font(.system(size: 14.5, weight: .medium))
                Spacer()
                Toggle("", isOn: $rangeAllDay)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel("全天")
            }
            .padding(.horizontal, 4)

            if !rangeAllDay { alertRow }
            HStack(spacing: 6) {
                Image(systemName: rangeSchedule == nil ? "exclamationmark.circle" : "clock")
                    .font(.system(size: 12, weight: .medium))
                Text(rangeSummary)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .foregroundStyle(rangeSchedule == nil ? ThingsTheme.overdueRed : Color.secondary)
            .padding(.horizontal, 4)
        }
        .onChange(of: rangeAllDay) { _, allDay in
            if allDay && (activeRangeField == .startTime || activeRangeField == .endTime) {
                activeRangeField = nil
            }
        }
    }

    private func rangeRow(title: String, dateField: RangeField, timeField: RangeField,
                          date: Binding<Date>, time: Binding<Date>, showsTime: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 34, alignment: .leading)
            rangeDateField(title, selection: date, field: dateField)
            if showsTime {
                rangeTimeField(title, selection: time, field: timeField)
            }
        }
    }

    private func rangeDateField(_ title: String, selection: Binding<Date>, field: RangeField) -> some View {
        Button {
            activeRangeField = field
        } label: {
            Text(Self.dateFormatter.string(from: selection.wrappedValue))
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: 34)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(activeRangeField == field ? ThingsTheme.accentBlue.opacity(0.72) : Color.secondary.opacity(0.18),
                                      lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)日期")
        .popover(isPresented: fieldBinding(field), arrowEdge: .bottom) {
            RangeDatePickerPopover(title: "\(title)日期", selection: selection) {
                activeRangeField = nil
            }
        }
    }

    private func rangeTimeField(_ title: String, selection: Binding<Date>, field: RangeField) -> some View {
        Button {
            activeRangeField = field
        } label: {
            Text(Self.timeFormatter.string(from: selection.wrappedValue))
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .frame(width: 96, alignment: .center)
                .frame(height: 34)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(activeRangeField == field ? ThingsTheme.accentBlue.opacity(0.72) : Color.secondary.opacity(0.18),
                                      lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)时间")
        .popover(isPresented: fieldBinding(field), arrowEdge: .bottom) {
            RangeTimePickerPopover(title: "\(title)时间", selection: selection) {
                activeRangeField = nil
            }
        }
    }

    private func fieldBinding(_ field: RangeField) -> Binding<Bool> {
        Binding(
            get: { activeRangeField == field },
            set: { presented in
                if !presented && activeRangeField == field {
                    activeRangeField = nil
                }
            }
        )
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                onClear()
            } label: {
                Text("清除").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(item.effectiveScheduleDate == nil || item.isRecurring)
            .help(item.isRecurring ? "请先取消重复规则，再清除日期" : "清除任务日期")

            Button {
                apply()
            } label: {
                Text("确定").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(ThingsTheme.accentBlue)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(mode == .range && rangeSchedule == nil)
        }
    }

    private var startDateBinding: Binding<Date> {
        Binding(get: { rangeStartDate }, set: { value in
            rangeStartDate = calendar.startOfDay(for: value)
            ensureValidEnd()
        })
    }

    private var startTimeBinding: Binding<Date> {
        Binding(get: { rangeStartTime }, set: { value in
            rangeStartTime = Self.minutePrecision(value, calendar: calendar)
            ensureValidEnd()
        })
    }

    private var endTimeBinding: Binding<Date> {
        Binding(get: { rangeEndTime }, set: { value in
            rangeEndTime = Self.minutePrecision(value, calendar: calendar)
        })
    }

    private var combinedRange: (start: Date, end: Date)? {
        if rangeAllDay {
            let start = calendar.startOfDay(for: rangeStartDate)
            let end = calendar.startOfDay(for: rangeEndDate)
            return end >= start ? (start, end) : nil
        }
        guard let start = Self.combined(date: rangeStartDate, time: rangeStartTime, calendar: calendar),
              let end = Self.combined(date: rangeEndDate, time: rangeEndTime, calendar: calendar),
              end > start else { return nil }
        return (start, end)
    }

    private var rangeSchedule: QuickSchedule? {
        guard !item.isRecurring, let range = combinedRange else { return nil }
        return .range(start: range.start, end: range.end, isAllDay: rangeAllDay)
    }

    private var rangeSummary: String {
        if item.isRecurring {
            return "重复任务请先取消重复，再设置时间段。"
        }
        guard let range = combinedRange else {
            return rangeAllDay ? "结束日期不能早于开始日期" : "结束时间需晚于开始时间"
        }
        if rangeAllDay {
            let days = (calendar.dateComponents([.day], from: range.start, to: range.end).day ?? 0) + 1
            return "全天 · 共 \(days) 天"
        }
        let minutes = max(1, Int(range.end.timeIntervalSince(range.start) / 60))
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let remainingMinutes = minutes % 60
        var parts: [String] = []
        if days > 0 { parts.append("\(days) 天") }
        if hours > 0 { parts.append("\(hours) 小时") }
        if remainingMinutes > 0 { parts.append("\(remainingMinutes) 分钟") }
        return "共 " + parts.joined(separator: " ")
    }

    private var currentTimeText: String {
        if let range = item.scheduleRange(calendar: calendar) {
            return item.hasDueTime
                ? "\(Self.timeFormatter.string(from: range.start))–\(Self.timeFormatter.string(from: range.end))"
                : "全天"
        }
        guard let date = item.effectiveScheduleDate else { return "未设置" }
        return item.hasDueTime ? Self.timeFormatter.string(from: date) : "全天"
    }

    private func ensureValidEnd() {
        guard !rangeAllDay else {
            if calendar.startOfDay(for: rangeEndDate) < calendar.startOfDay(for: rangeStartDate) {
                rangeEndDate = calendar.startOfDay(for: rangeStartDate)
            }
            return
        }
        guard let start = Self.combined(date: rangeStartDate, time: rangeStartTime, calendar: calendar),
              let end = Self.combined(date: rangeEndDate, time: rangeEndTime, calendar: calendar),
              end <= start else { return }
        rangeEndDate = calendar.startOfDay(for: start)
        rangeEndTime = Self.minutePrecision(calendar.date(byAdding: .hour, value: 1, to: start) ?? start,
                                            calendar: calendar)
    }

    private var alerts: [Int] { chosenAlerts ?? item.alertMinutes ?? [0] }

    private func alertName(_ minutes: Int) -> String {
        switch minutes {
        case -1: return "结束时"
        case 0: return mode == .range ? "开始时" : "准时"
        case 1440: return "提前 1 天"
        case 60, 120: return "提前 \(minutes / 60) 小时"
        default: return "提前 \(minutes) 分钟"
        }
    }

    private var alertRow: some View {
        let summary = alerts.count > 1 ? "\(alerts.count) 个提醒" : alerts.first.map(alertName) ?? "无提醒"
        return editorRow(title: "提醒", icon: "bell", value: summary) { pickingAlerts = true }
            .popover(isPresented: $pickingAlerts) {
                VStack(alignment: .leading, spacing: 11) {
                    Button("无提醒") { chosenAlerts = [] }.buttonStyle(.plain)
                    let options = Set([0, 5, 15, 30, 60, 120, 1440] + alerts.filter { $0 >= 0 }).sorted()
                    ForEach(options + (mode == .range ? [-1] : []), id: \.self) { value in
                        Toggle(alertName(value), isOn: Binding(get: { alerts.contains(value) }, set: { enabled in
                            chosenAlerts = enabled ? (alerts + [value]).sorted() : alerts.filter { $0 != value }
                        }))
                    }
                    Divider()
                    HStack {
                        Text("提前")
                        TextField("分钟", value: $customMinutes, format: .number.grouping(.never)).frame(width: 60)
                        Text("分钟")
                        Button("添加") {
                            chosenAlerts = Set(alerts + [customMinutes]).sorted()
                        }.disabled(!(1...10080).contains(customMinutes))
                    }
                }.padding(16).background(ThingsTheme.canvasBackground)
            }
    }

    private func apply() {
        let schedule: QuickSchedule? = mode == .date ? .day(selectedDate) : rangeSchedule
        guard let schedule else { return }
        onApply(chosenAlerts.map { .alerts(schedule, $0) } ?? schedule)
    }

    private static func date(on day: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components) ?? day
    }

    private static func minutePrecision(_ date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: components) ?? date
    }

    private static func combined(date: Date, time: Date, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
        components.hour = timeComponents.hour
        components.minute = timeComponents.minute
        return calendar.date(from: components)
    }
}

private struct RangeDatePickerPopover: View {
    let title: String
    @Binding var selection: Date
    let onDismiss: () -> Void

    @State private var displayedMonth: Date
    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter
    }()

    init(title: String, selection: Binding<Date>, onDismiss: @escaping () -> Void) {
        self.title = title
        self._selection = selection
        self.onDismiss = onDismiss
        _displayedMonth = State(initialValue: CalendarGridHelper.startOfMonth(for: selection.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("今天") {
                    let today = Calendar.current.startOfDay(for: Date())
                    selection = today
                    onDismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(ThingsTheme.accentBlue)
            }

            HStack(spacing: 6) {
                Text(Self.monthFormatter.string(from: displayedMonth))
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                monthButton("上个月", icon: "chevron.left", delta: -1)
                monthButton("下个月", icon: "chevron.right", delta: 1)
            }

            HStack(spacing: 3) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { weekday in
                    Text(weekday)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(CalendarGridHelper.monthGridDays(for: displayedMonth, calendar: calendar), id: \.self) { day in
                    dayButton(day)
                }
            }
        }
        .padding(14)
        .frame(width: 292)
        .background(ThingsTheme.cardBackground)
    }

    private func monthButton(_ help: String, icon: String, delta: Int) -> some View {
        Button {
            if let month = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
                displayedMonth = CalendarGridHelper.startOfMonth(for: month, calendar: calendar)
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(day)
        let inMonth = calendar.component(.month, from: day) == calendar.component(.month, from: displayedMonth)
            && calendar.component(.year, from: day) == calendar.component(.year, from: displayedMonth)
        let dayNumber = calendar.component(.day, from: day)

        return Button {
            selection = calendar.startOfDay(for: day)
            onDismiss()
        } label: {
            Text(String(dayNumber))
                .font(.system(size: 14, weight: isSelected ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isSelected ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.42)))
                .frame(width: 34, height: 34)
                .background(isSelected ? ThingsTheme.accentBlue : Color.clear, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(isToday && !isSelected ? ThingsTheme.accentBlue.opacity(0.72) : Color.clear,
                                      lineWidth: 1.4)
                        .padding(2)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(calendar.component(.month, from: day))月\(dayNumber)日")
    }
}

private struct RangeTimePickerPopover: View {
    let title: String
    @Binding var selection: Date
    let onDismiss: () -> Void

    private let calendar = Calendar.current

    private var hour: Int { calendar.component(.hour, from: selection) }
    private var minute: Int { calendar.component(.minute, from: selection) }

    var body: some View {
        VStack(spacing: 13) {
            Text(title).font(.system(size: 14, weight: .semibold))

            HStack(alignment: .bottom, spacing: 8) {
                unitMenu("小时", selected: hour, values: 0..<24) { value in
                    update(hour: value)
                }
                Text(":").font(.system(size: 18, weight: .semibold)).padding(.bottom, 7)
                unitMenu("分钟", selected: minute, values: 0..<60) { value in
                    update(minute: value)
                }
            }

            Button("完成") { onDismiss() }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
        .frame(width: 226)
        .background(ThingsTheme.cardBackground)
    }

    private func unitMenu(_ label: String, selected: Int, values: Range<Int>,
                          onSelect: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Menu {
                ForEach(values, id: \.self) { value in
                    Button(selected == value ? "✓ " + String(format: "%02d", value) : String(format: "%02d", value)) {
                        onSelect(value)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(String(format: "%02d", selected))
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(width: 88, height: 34)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(label)
            .accessibilityValue(String(format: "%02d", selected))
        }
    }

    private func update(hour newHour: Int? = nil, minute newMinute: Int? = nil) {
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: selection)
        if let newHour { components.hour = newHour }
        if let newMinute { components.minute = newMinute }
        if let updated = calendar.date(from: components) {
            selection = updated
        }
    }
}
