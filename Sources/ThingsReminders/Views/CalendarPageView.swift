import AppKit
import SwiftUI
import ThingsRemindersCore

struct CalendarPageView: View {
    enum CalendarMode: String, CaseIterable, Identifiable {
        case month = "月"
        case week = "周"
        case planner = "排期"

        var id: String { rawValue }
    }

    @Bindable var state: AppState
    let taskRow: (TaskDisplayEntry) -> AnyView

    @State private var mode: CalendarMode = .month
    @State private var displayedMonth: Date
    @State private var dropTargetedDay: Date?
    @State private var lastTappedDay: Date?
    @State private var lastTapTime: TimeInterval = 0
    @State private var pendingScrollToID: String?
    @State private var showCalendarsFilterPopover = false
    @State private var agendaWidth: CGFloat?
    @State private var dragStartAgendaWidth: CGFloat?
    @State private var isHoveringSplitDivider = false

    private let weekdaySymbols = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private static let monthTitleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    private static let weekRangeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    private static let selectedDayTitleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 · EEEE"
        return f
    }()

    private var calendar: Calendar {
        CalendarGridHelper.mondayFirstCalendar(basedOn: .current)
    }

    init(state: AppState, taskRow: @escaping (TaskDisplayEntry) -> AnyView) {
        self.state = state
        self.taskRow = taskRow
        let cal = CalendarGridHelper.mondayFirstCalendar(basedOn: .current)
        _displayedMonth = State(initialValue: CalendarGridHelper.startOfMonth(for: state.calendarSelectedDate, calendar: cal))
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date
            let days = mode == .month
                ? CalendarGridHelper.monthGridDays(for: displayedMonth, calendar: calendar)
                : CalendarGridHelper.weekGridDays(containing: state.calendarSelectedDate, calendar: calendar)
            let grouped = state.remindersGroupedByDay(
                forDays: days,
                includeCompleted: state.showCompletedInUserList,
                calendar: calendar
            )
            let groupedEvents = state.calendarEventsGroupedByDay(forDays: days, calendar: calendar)
            let selectedDayStart = calendar.startOfDay(for: state.calendarSelectedDate)
            let isSelectedDayInGrid = days.contains { calendar.isDate($0, inSameDayAs: selectedDayStart) }
            let selectedEvents = isSelectedDayInGrid
                ? (groupedEvents[selectedDayStart] ?? [])
                : state.visibleCalendarEvents(onDay: state.calendarSelectedDate, calendar: calendar)
            let selectedItems = (isSelectedDayInGrid
                ? (grouped[selectedDayStart] ?? [])
                : state.reminders(
                    onDay: state.calendarSelectedDate,
                    includeCompleted: state.showCompletedInUserList,
                    calendar: calendar
                ))
                .filter(state.matchesTagFilter)
            let todayStart = calendar.startOfDay(for: now)
            let displayedMonthStart = CalendarGridHelper.startOfMonth(for: displayedMonth, calendar: calendar)
            let dropTargetedDayStart = dropTargetedDay.map { calendar.startOfDay(for: $0) }
            let overdueCount = state.overdueCountForToday(now: now, calendar: calendar)
            let rowCount = max(1, days.count / 7)

            GeometryReader { geo in
                let defaultAgendaWidth = min(350, max(270, geo.size.width * 0.38))
                let maxAgendaWidth = max(250, geo.size.width * 0.52)
                let resolvedAgendaWidth = min(maxAgendaWidth, max(250, agendaWidth ?? defaultAgendaWidth))
                let availableGridHeight = max(240, geo.size.height - 90)
                let computedMonthCellHeight = max(58, floor((availableGridHeight - CGFloat(rowCount - 1) * 4 - 16) / CGFloat(rowCount)))
                let monthMaxChips = computedMonthCellHeight >= 92 ? 3 : (computedMonthCellHeight >= 66 ? 2 : 1)
                let weekCellHeight = max(220, availableGridHeight - 16)

                VStack(spacing: 0) {
                    // Navigation toolbar
                    HStack(spacing: 10) {
                        Text(periodTitle(for: days))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)

                        if overdueCount > 0 {
                            Button {
                                state.selectedDestination = .smart(.today)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .font(.system(size: 10.5))
                                    Text("逾期 \(overdueCount) 项")
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                }
                                .foregroundStyle(ThingsTheme.overdueRed)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(ThingsTheme.overdueRed.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                            .help("前往「今天」查看逾期任务")
                        }

                        Spacer()

                        calendarFilterControl

                        Picker("视图", selection: $mode) {
                            ForEach(CalendarMode.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 142)
                        .controlSize(.small)

                        Button {
                            shiftPeriod(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 22)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help(mode == .month ? "上个月" : "上一周")

                        Button("今天") {
                            let today = calendar.startOfDay(for: now)
                            selectDay(today)
                            displayedMonth = CalendarGridHelper.startOfMonth(for: today, calendar: calendar)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.accentBlue.opacity(0.11)))

                        Button {
                            shiftPeriod(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 22)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help(mode == .month ? "下个月" : "下一周")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 10)

                    Divider().background(ThingsTheme.hairline)

                    if mode == .planner {
                        WeekPlanner(state: state, days: days)
                    } else {
                    // Left-right split: calendar grid on the left, selected-day agenda on the right
                    HStack(spacing: 0) {
                        // Left Pane — Calendar Grid
                        VStack(spacing: 0) {
                            LazyVGrid(columns: columns, spacing: 4) {
                                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                                    Text(symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(index >= 5 ? .tertiary : .secondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.bottom, 2)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 4)

                            ScrollView(.vertical) {
                                LazyVGrid(columns: columns, spacing: 4) {
                                    ForEach(days, id: \.self) { day in
                                        let dayStart = calendar.startOfDay(for: day)
                                        let dayItems = (grouped[dayStart] ?? []).filter(state.matchesTagFilter)
                                        let dayEvents = groupedEvents[dayStart] ?? []
                                        dayCell(
                                            day: day,
                                            events: dayEvents,
                                            items: dayItems,
                                            now: now,
                                            todayStart: todayStart,
                                            selectedDayStart: selectedDayStart,
                                            displayedMonthStart: displayedMonthStart,
                                            dropTargetedDayStart: dropTargetedDayStart,
                                            minHeight: mode == .month ? computedMonthCellHeight : weekCellHeight,
                                            maxChips: mode == .month ? monthMaxChips : 8
                                        )
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
                                .appScrollBarStyle(.slimOverlay)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Draggable vertical split divider
                        agendaSplitHandle(totalWidth: geo.size.width, currentWidth: resolvedAgendaWidth)

                        // Right Pane — Selected Day Agenda
                        VStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(Self.selectedDayTitleFormatter.string(from: state.calendarSelectedDate))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    if let rel = relativeDayTag(for: state.calendarSelectedDate, now: now) {
                                        Text(rel)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(ThingsTheme.accentBlue)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(ThingsTheme.accentBlue.opacity(0.11)))
                                            .fixedSize(horizontal: true, vertical: false)
                                    }

                                    Spacer(minLength: 4)

                                    Button {
                                        let targetDay = state.calendarSelectedDate
                                        Task {
                                            await state.createTask(onDay: targetDay, calendar: calendar)
                                            pendingScrollToID = state.expandedReminderID
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "plus")
                                                .font(.system(size: 10.5, weight: .semibold))
                                            Text("新建")
                                                .font(.system(size: 11.5, weight: .medium))
                                        }
                                        .foregroundStyle(ThingsTheme.accentBlue)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.accentBlue.opacity(0.10)))
                                    }
                                    .buttonStyle(.plain)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .help("在此日期新建待办")
                                }

                                Text(selectedEvents.isEmpty ? "\(selectedItems.count) 项待办" : "\(selectedEvents.count) 个日程 · \(selectedItems.count) 项待办")
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .padding(.bottom, 8)

                            Divider()
                                .opacity(0.5)

                            ScrollViewReader { proxy in
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 2) {
                                        if !selectedEvents.isEmpty {
                                            CalendarPromptSection(
                                                events: selectedEvents,
                                                day: state.calendarSelectedDate,
                                                compact: true
                                            )
                                            .padding(.horizontal, 6)
                                            .padding(.top, 8)
                                            .padding(.bottom, selectedItems.isEmpty ? 6 : 8)

                                            if !selectedItems.isEmpty {
                                                Divider()
                                                    .opacity(0.45)
                                                    .padding(.horizontal, 10)
                                                    .padding(.bottom, 6)
                                            }
                                        }

                                        if selectedEvents.isEmpty && selectedItems.isEmpty {
                                            VStack(spacing: 8) {
                                                Image(systemName: "calendar.day.timeline.left")
                                                    .font(.system(size: 28, weight: .light))
                                                    .foregroundStyle(Color(hex: SmartList.calendar.accentColorHex).opacity(0.32))
                                                Text("这一天暂无日程或待办安排")
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(.secondary)
                                                Text("可将任务拖拽到左侧日期格")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .multilineTextAlignment(.center)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, 16)
                                            .padding(.top, 48)
                                        } else {
                                            ForEach(state.displayEntries(for: selectedItems, includeCompletedChildren: state.showCompletedInUserList)) { entry in
                                                taskRow(entry)
                                                    .id(entry.id)
                                            }
                                            .padding(.top, selectedEvents.isEmpty ? 6 : 0)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.bottom, 56)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .appScrollBarStyle(.slimOverlay)
                                }
                                .taskMenus(state: state)
                                .onChange(of: state.expandedReminderID) { _, newID in
                                    guard let newID, selectedItems.contains(where: { $0.id == newID }) else { return }
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        proxy.scrollTo(newID, anchor: .center)
                                    }
                                }
                                .onChange(of: pendingScrollToID) { _, newID in
                                    guard let newID else { return }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            proxy.scrollTo(newID, anchor: .center)
                                        }
                                        pendingScrollToID = nil
                                    }
                                }
                            }
                        }
                        .frame(width: resolvedAgendaWidth)
                        .frame(maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .onDisappear {
            if isHoveringSplitDivider {
                isHoveringSplitDivider = false
                NSCursor.pop()
            }
        }
        .task {
            if state.calendarAuthState == .notDetermined && !state.bridge.hasAttemptedCalendarAuthPrompt {
                await state.requestCalendarAccessAndLoad(around: displayedMonth, calendar: calendar)
            } else if state.calendarAuthState == .fullAccess {
                await state.ensureCalendarEventsLoaded(covering: displayedMonth, calendar: calendar)
            }
        }
        .onChange(of: displayedMonth) { _, newMonth in
            Task {
                await state.ensureCalendarEventsLoaded(covering: newMonth, calendar: calendar)
            }
        }
        .onChange(of: state.calendarSelectedDate) { _, newDay in
            Task {
                await state.ensureCalendarEventsLoaded(covering: newDay, calendar: calendar)
            }
        }
    }

    private func agendaSplitHandle(totalWidth: CGFloat, currentWidth: CGFloat) -> some View {
        Rectangle()
            .fill(ThingsTheme.hairline)
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering && !isHoveringSplitDivider {
                            isHoveringSplitDivider = true
                            NSCursor.resizeLeftRight.push()
                        } else if !hovering && isHoveringSplitDivider {
                            isHoveringSplitDivider = false
                            NSCursor.pop()
                        }
                    }
                    .onDisappear {
                        if isHoveringSplitDivider {
                            isHoveringSplitDivider = false
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let base = dragStartAgendaWidth ?? currentWidth
                                if dragStartAgendaWidth == nil {
                                    dragStartAgendaWidth = base
                                }
                                let maxAllowed = max(250, totalWidth * 0.52)
                                agendaWidth = min(maxAllowed, max(250, base - value.translation.width))
                            }
                            .onEnded { _ in
                                dragStartAgendaWidth = nil
                            }
                    )
            )
            .zIndex(1)
    }

    @ViewBuilder
    private var calendarFilterControl: some View {
        switch state.calendarAuthState {
        case .notDetermined:
            Button {
                Task {
                    await state.requestCalendarAccessAndLoad(around: displayedMonth, calendar: calendar)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 11))
                    Text("连接系统日历")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Color(hex: SmartList.calendar.accentColorHex))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: SmartList.calendar.accentColorHex).opacity(0.11)))
            }
            .buttonStyle(.plain)

        case .denied, .restricted:
            Button {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 11))
                    Text("日历权限未开启")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("前往系统设置开启日历访问权限")

        case .fullAccess:
            if !state.systemCalendars.isEmpty {
                let visibleCount = state.systemCalendars.filter { !state.hiddenSystemCalendarIDs.contains($0.id) }.count
                let isFiltered = visibleCount < state.systemCalendars.count
                Button {
                    showCalendarsFilterPopover = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11))
                        Text(isFiltered ? "日历 (\(visibleCount)/\(state.systemCalendars.count))" : "日历")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(isFiltered ? ThingsTheme.accentBlue : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(isFiltered ? ThingsTheme.accentBlue.opacity(0.12) : Color.secondary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("筛选要显示的系统日历")
                .popover(isPresented: $showCalendarsFilterPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("显示系统日历")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if isFiltered {
                                Button("全选") {
                                    state.showAllSystemCalendars()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11))
                                .foregroundStyle(ThingsTheme.accentBlue)
                            }
                        }

                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(state.systemCalendars) { cal in
                                    let isVisible = !state.hiddenSystemCalendarIDs.contains(cal.id)
                                    Button {
                                        state.toggleSystemCalendarVisibility(cal.id)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: isVisible ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 13))
                                                .foregroundStyle(isVisible ? Color(hex: cal.colorHex) : .secondary.opacity(0.5))
                                            VStack(alignment: .leading, spacing: 0) {
                                                Text(cal.title)
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                if !cal.sourceTitle.isEmpty {
                                                    Text(cal.sourceTitle)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(.tertiary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .appScrollBarStyle(.slimOverlay)
                        }
                        .frame(maxHeight: 240)
                    }
                    .padding(12)
                    .frame(width: 230)
                }
            }
        }
    }

    private func dayCell(
        day: Date,
        events: [CalendarEventItem],
        items: [ReminderItem],
        now: Date,
        todayStart: Date,
        selectedDayStart: Date,
        displayedMonthStart: Date,
        dropTargetedDayStart: Date?,
        minHeight: CGFloat,
        maxChips: Int
    ) -> some View {
        let dayStart = calendar.startOfDay(for: day)
        let isToday = (dayStart == todayStart)
        let isSelected = (dayStart == selectedDayStart)
        let isCurrentMonth = mode == .week || calendar.isDate(dayStart, equalTo: displayedMonthStart, toGranularity: .month)
        let isDropTarget = (dropTargetedDayStart == dayStart)
        let dayNumber = calendar.component(.day, from: dayStart)
        let allocation = allocateChipSlots(eventCount: events.count, taskCount: items.count, maxChips: maxChips)
        let totalCount = events.count + items.count
        let shownCount = allocation.events + allocation.tasks

        return VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 4) {
                Text("\(dayNumber)")
                    .font(.system(size: 11.5, weight: isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(isToday ? .white : (isCurrentMonth ? .primary : .secondary.opacity(0.45)))
                    .frame(width: 20, height: 20)
                    .background(
                        Circle()
                            .fill(isToday ? ThingsTheme.accentBlue : Color.clear)
                    )

                Spacer(minLength: 0)

                if totalCount > maxChips {
                    Text("\(totalCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.11)))
                }
            }

            ForEach(events.prefix(allocation.events)) { event in
                eventChip(event: event, day: dayStart)
            }

            ForEach(items.prefix(allocation.tasks)) { item in
                dayChip(item: item, now: now)
            }

            if totalCount > shownCount {
                Text("+\(totalCount - shownCount) 项")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
            }

            Spacer(minLength: 0)
        }
        .padding(5)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? ThingsTheme.accentBlue.opacity(0.08) : (isCurrentMonth ? ThingsTheme.cardBackground : Color.secondary.opacity(0.03)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDropTarget ? ThingsTheme.accentBlue : (isSelected ? ThingsTheme.accentBlue.opacity(0.65) : ThingsTheme.cardBorder.opacity(0.7)),
                    lineWidth: isDropTarget ? 2 : (isSelected ? 1.4 : 0.8)
                )
        )
        .animation(ThingsMotion.hover, value: isDropTarget)
        .animation(ThingsMotion.selection, value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture {
            let tapTime = ProcessInfo.processInfo.systemUptime
            let isSameDayAsLast = lastTappedDay.map { calendar.isDate($0, inSameDayAs: dayStart) } ?? false
            let isDoubleClick = isSameDayAsLast && (tapTime - lastTapTime) <= NSEvent.doubleClickInterval

            lastTappedDay = dayStart
            lastTapTime = tapTime

            if isDoubleClick {
                lastTappedDay = nil
                lastTapTime = 0
                selectDay(dayStart)
                if mode == .month && !isCurrentMonth {
                    displayedMonth = CalendarGridHelper.startOfMonth(for: dayStart, calendar: calendar)
                }
                Task {
                    await state.createTask(onDay: dayStart, calendar: calendar)
                    pendingScrollToID = state.expandedReminderID
                }
            } else {
                // Single click selects without shifting displayedMonth so a follow-up double click lands on the exact same cell.
                selectDay(dayStart)
            }
        }
        .dropDestination(for: String.self) { payloads, _ in
            guard let raw = payloads.first,
                  let payload = DragPayload.parse(raw),
                  case .tasks = payload else {
                return false
            }
            Task { @MainActor in
                selectDay(dayStart)
                await state.handleDrop(payload, ontoCalendarDay: dayStart, calendar: calendar)
            }
            return true
        } isTargeted: { targeted in
            let allowHighlight = targeted && state.bridge.activeDragKind != .project
            if allowHighlight {
                dropTargetedDay = dayStart
            } else if dropTargetedDay.map({ calendar.isDate($0, inSameDayAs: dayStart) }) == true {
                dropTargetedDay = nil
            }
        }
    }

    private func allocateChipSlots(eventCount: Int, taskCount: Int, maxChips: Int) -> (events: Int, tasks: Int) {
        guard maxChips > 0 else { return (0, 0) }
        if eventCount == 0 { return (0, min(taskCount, maxChips)) }
        if taskCount == 0 { return (min(eventCount, maxChips), 0) }
        if maxChips == 1 { return (1, 0) }
        let preferredEvents = max(1, min(eventCount, maxChips / 2))
        let allocatedTasks = min(taskCount, maxChips - preferredEvents)
        let remaining = maxChips - preferredEvents - allocatedTasks
        let finalEvents = min(eventCount, preferredEvents + remaining)
        return (finalEvents, allocatedTasks)
    }

    private func eventChip(event: CalendarEventItem, day: Date) -> some View {
        let color = Color(hex: event.calendarColorHex)
        let timeText = event.compactTimeLabel(on: day, calendar: calendar)
        let displayTitle = event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "无标题日程" : event.title

        return HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(color)
                .frame(width: 2.5, height: 10)

            if !timeText.isEmpty {
                Text(timeText)
                    .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(color)
            }

            Text(displayTitle)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color.opacity(0.14))
        )
    }

    private func dayChip(item: ReminderItem, now: Date) -> some View {
        let listColor = state.list(for: item.listID).map { Color(hex: $0.colorHex) } ?? ThingsTheme.accentBlue
        let isOverdue = item.isOverdue(now: now, calendar: calendar)
        let isEvening = !item.isCompleted && item.isEvening(now: now, calendar: calendar)
        let chipTint: Color = item.isCompleted
            ? .secondary
            : (isOverdue ? ThingsTheme.overdueRed : (isEvening ? ThingsTheme.eveningTint : listColor))
        let displayTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "无标题待办" : item.title

        return HStack(spacing: 3) {
            if isEvening {
                Image(systemName: "moon.fill")
                    .font(.system(size: 7.5))
                    .foregroundStyle(ThingsTheme.eveningTint)
            } else {
                Circle()
                    .fill(item.isCompleted ? Color.secondary.opacity(0.45) : chipTint)
                    .frame(width: 4.5, height: 4.5)
            }

            if item.priority != .none && !item.isCompleted {
                Text(item.priority.symbolText)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(item.priority == .high ? ThingsTheme.overdueRed : (item.priority == .medium ? .orange : ThingsTheme.accentBlue))
            }

            if item.hasDueTime, let due = item.dueDate {
                Text(TaskDateFormatter.timeFormatter.string(from: due))
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(isOverdue ? ThingsTheme.overdueRed : .secondary)
            }

            Text(displayTitle)
                .font(.system(size: 10))
                .foregroundStyle(item.isCompleted ? .secondary : (isOverdue ? ThingsTheme.overdueRed : .primary))
                .strikethrough(item.isCompleted)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(chipTint.opacity(0.11))
        )
    }

    // MARK: - Helpers

    private func selectDay(_ day: Date) {
        let target = calendar.startOfDay(for: day)
        if !calendar.isDate(state.calendarSelectedDate, inSameDayAs: target) {
            if let expandedID = state.expandedReminderID {
                if let win = NSApp.keyWindow,
                   ExpandedCardAnchorRegistry.shared.commitAndCollapse(for: win, reminderID: expandedID) {
                    // Saved and collapsed synchronously before switching days.
                } else {
                    state.expandedReminderID = nil
                }
            }
            state.clearSelection()
            state.calendarSelectedDate = target
        }
    }

    private func shiftPeriod(by offset: Int) {
        if mode == .month {
            if let nextMonth = calendar.date(byAdding: .month, value: offset, to: displayedMonth) {
                let start = CalendarGridHelper.startOfMonth(for: nextMonth, calendar: calendar)
                displayedMonth = start
                let today = calendar.startOfDay(for: Date())
                if calendar.isDate(today, equalTo: start, toGranularity: .month) {
                    selectDay(today)
                } else {
                    selectDay(start)
                }
            }
        } else {
            if let nextDay = calendar.date(byAdding: .day, value: offset * 7, to: state.calendarSelectedDate) {
                let target = calendar.startOfDay(for: nextDay)
                selectDay(target)
                displayedMonth = CalendarGridHelper.startOfMonth(for: target, calendar: calendar)
            }
        }
    }

    private func periodTitle(for days: [Date]) -> String {
        if mode != .month, let first = days.first, let last = days.last {
            return "\(Self.weekRangeFormatter.string(from: first)) – \(Self.weekRangeFormatter.string(from: last))"
        }
        return Self.monthTitleFormatter.string(from: displayedMonth)
    }

    private func relativeDayTag(for date: Date, now: Date) -> String? {
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        let startNow = calendar.startOfDay(for: now)
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: startNow),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: startNow),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天"
        }
        return nil
    }
}
