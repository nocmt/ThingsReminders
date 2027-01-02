import AppKit
import SwiftUI
import ThingsRemindersCore

struct TaskListView: View {
    @Bindable var state: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var dropTargetedProjectCardID: String?
    @State private var draggedProjectCardID: String?
    @State private var isDropTargetedProjectListBottom = false
    @State private var draggedTaskRowID: String?
    @State private var dropTargetedTaskRowID: String?
    @State private var isCanvasDropTargeted = false

    private enum ResolvedDestinationData {
        case all([ReminderItem])
        case inbox([ReminderItem])
        case today(daytime: [ReminderItem], evening: [ReminderItem])
        case upcoming([ReminderSection])
        case anytime([ReminderSection])
        case trash
        case tagged([ReminderItem])
        case someday([ReminderItem])
        case area(String, [ReminderItem])
        case project(String, [ReminderItem])
        case logbook(LogbookPage)
        case abandoned([ReminderItem])
        case calendar
        case matrix([MatrixSection])

        var tags: [String] {
            var tagSet: Set<String> = []
            func collect(_ items: [ReminderItem]) {
                for item in items {
                    for tag in item.displayTags {
                        tagSet.insert(tag)
                    }
                }
            }
            switch self {
            case .all(let items), .tagged(let items), .inbox(let items), .someday(let items), .area(_, let items), .project(_, let items),
                 .abandoned(let items):
                collect(items)
            case .today(let daytime, let evening):
                collect(daytime)
                collect(evening)
            case .upcoming(let sections), .anytime(let sections):
                for section in sections {
                    collect(section.items)
                }
            case .matrix(let sections):
                for section in sections { collect(section.visibleItems) }
            case .trash, .logbook, .calendar:
                return []
            }
            return tagSet.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
    }

    private func resolveDestinationData(now: Date, calendar: Calendar) -> ResolvedDestinationData {
        switch state.selectedDestination {
        case .smart(.all):
            return .all(state.allReminders())
        case .smart(.inbox):
            return .inbox(state.inboxReminders(now: now, calendar: calendar))
        case .smart(.today):
            return .today(
                daytime: state.todayDaytimeReminders(now: now, calendar: calendar),
                evening: state.todayEveningReminders(now: now, calendar: calendar)
            )
        case .smart(.week):
            return .upcoming(state.weekSections(now: now, calendar: calendar))
        case .smart(.upcoming):
            return .upcoming(state.upcomingSections(now: now, calendar: calendar))
        case .smart(.anytime):
            return .anytime(state.anytimeSections(now: now, calendar: calendar))
        case .smart(.tagged): return .tagged(state.tagBrowserItems)
        case .smart(.trash): return .trash
        case .smart(.someday):
            return .someday(state.somedayReminders())
        case .area(let areaName):
            return .area(areaName, state.areaDirectTasks(for: areaName, includeCompleted: state.showCompletedInUserList))
        case .project(let listID):
            return .project(listID, state.projectTasks(for: listID, includeCompleted: state.showCompletedInUserList))
        case .smart(.logbook):
            return .logbook(state.logbookPage(limit: state.logbookDisplayLimit, applySelectedTagFilter: true, now: now, calendar: calendar))
        case .smart(.abandoned):
            return .abandoned(state.abandonedReminders())
        case .smart(.matrix):
            return .matrix(state.matrixSections(applyFilter: false))
        case .smart(.calendar):
            return .calendar
        case .smart(.focus):
            return .calendar
        }
    }

    var body: some View {
        let dateContext = TaskDateFormatter.DateContext()
        let resolved = resolveDestinationData(now: dateContext.now, calendar: dateContext.calendar)
        let logbookPage: LogbookPage? = {
            if case .logbook(let page) = resolved { return page }
            return nil
        }()
        let rowContext = makeRowContext(dateContext: dateContext)
        let tags: [String] = {
            switch resolved {
            case .all, .area, .trash, .logbook, .calendar:
                return state.availableTagsForCurrentView(now: dateContext.now, calendar: dateContext.calendar)
            default:
                return resolved.tags
            }
        }()

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerWithSelectionPopovers(selectedIDs: rowContext.activeSelectedIDs)

                if ![SidebarDestination.smart(.calendar), .smart(.matrix), .smart(.logbook), .smart(.abandoned), .smart(.trash)].contains(state.selectedDestination) {
                    InlineTaskEntry(state: state)
                        .padding(.horizontal, 19)
                        .padding(.bottom, 10)
                }

                if state.selectedTagFilter != nil || (state.selectedDestination == .smart(.matrix) && !tags.isEmpty) {
                    TagFilterBar(tags: tags, selectedTag: $state.selectedTagFilter)
                        .padding(.bottom, 6)
                }

                if let errorMessage = state.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(ThingsTheme.overdueRed)
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button("关闭") { state.errorMessage = nil }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(ThingsTheme.overdueRed.opacity(0.09)))
                    .padding(.horizontal, 32)
                    .padding(.bottom, 8)
                }

                if case .trash = resolved {
                    TrashView(state: state)
                } else if state.selectedDestination == .smart(.calendar) {
                    CalendarPageView(state: state) { entry in
                        AnyView(taskEntryRow(entry, showListName: true, context: rowContext))
                    }
                } else if case .matrix(let sections) = resolved {
                    PriorityMatrixView(state: state, sections: state.selectedTagFilter == nil ? sections : state.matrixSections()) { entry in
                        taskEntryRow(entry, showListName: true, context: rowContext)
                    }
                } else if state.selectedDestination == .smart(.logbook) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if let logbookPage {
                                logbookContentView(page: logbookPage, context: rowContext)
                            }
                        }
                        .padding(.horizontal, 15)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 880, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(minHeight: 360, alignment: .top)
                        .appScrollBarStyle(.slimOverlay)
                        .animation(ThingsMotion.section, value: state.calendarEvents)
                    }
                    .taskMenus(state: state)
                } else if state.selectedDestination == .smart(.abandoned) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            abandonedContentView(context: rowContext)
                        }
                        .padding(.horizontal, 15)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 880, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(minHeight: 360, alignment: .top)
                        .appScrollBarStyle(.slimOverlay)
                    }
                    .taskMenus(state: state)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            contentForDestination(resolved: resolved, context: rowContext)
                            recentHistory(context: rowContext)
                        }
                        .padding(.horizontal, 15)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 880, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(minHeight: 360, alignment: .top)
                        .appScrollBarStyle(.slimOverlay)
                    }
                    .taskMenus(state: state)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(ThingsTheme.accentBlue.opacity(0.65), lineWidth: isCanvasDropTargeted ? 2 : 0)
                            .padding(6)
                            .allowsHitTesting(false)
                    )
                    .dropDestination(for: String.self) { payloads, _ in
                        defer { clearCanvasDragState() }
                        guard let raw = payloads.first,
                              let payload = DragPayload.parse(raw),
                              case .tasks(let ids) = payload,
                              !ids.isEmpty else {
                            return false
                        }
                        switch state.selectedDestination {
                        case .area(let areaName):
                            Task { @MainActor in
                                await state.handleDrop(payload, ontoArea: areaName)
                            }
                            return true
                        case .project(let listID):
                            Task { @MainActor in
                                await state.handleDrop(payload, ontoProject: listID)
                            }
                            return true
                        default:
                            return false
                        }
                    } isTargeted: { targeted in
                        guard canAcceptCanvasDrop else {
                            isCanvasDropTargeted = false
                            return
                        }
                        if targeted {
                            isCanvasDropTargeted = (state.bridge.activeDragKind != .project && draggedProjectCardID == nil)
                        } else {
                            isCanvasDropTargeted = false
                        }
                    }
                    .onHover { _ in
                        if NSEvent.pressedMouseButtons == 0 && (
                            state.bridge.activeDragKind != nil
                            || draggedProjectCardID != nil
                            || draggedTaskRowID != nil
                            || dropTargetedTaskRowID != nil
                        ) {
                            clearCanvasDragState()
                        }
                    }
                }

            }
            .background(ThingsTheme.canvasBackground)

            if rowContext.activeSelectedIDs.count > 1 {
                selectionBar(rowContext.activeSelectedIDs.count).padding(.bottom, state.toast == nil ? 14 : 65)
            }
            if let toast = state.toast {
                toastBanner(toast)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: state.toast?.id)
        .onChange(of: state.isWhenPopoverForSelectionPresented) { _, presented in
            if !presented {
                state.focusRecurrenceInWhenPopover = false
                state.focusDeadlineInWhenPopover = false
            }
        }
    }

    private func selectionBar(_ count: Int) -> some View {
        HStack(spacing: 13) {
            Text("已选 \(count)").font(.callout.monospacedDigit())
            Button { state.isWhenPopoverForSelectionPresented = true } label: { Image(systemName: "calendar") }.help("日期")
            Menu {
                ForEach(TaskPriority.allCases) { priority in
                    Button(priority.displayName) { Task { await state.setPriorityOnSelected(priority) } }
                }
            } label: { Image(systemName: "flag") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("优先级")
            Button { state.isMovePopoverForSelectionPresented = true } label: { Image(systemName: "folder") }.help("移动")
            Button { state.isTagsPopoverForSelectionPresented = true } label: { Image(systemName: "tag") }.help("标签")
            Menu {
                Button("切换完成状态") { Task { await state.toggleCompleteSelected() } }
                Button("放弃") { Task { await state.cancelSelected() } }
                Divider()
                Button("移到垃圾桶", role: .destructive) { Task { await state.deleteSelected() } }
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Button { state.clearSelection() } label: { Image(systemName: "xmark") }.help("取消选择")
        }
        .buttonStyle(.plain).font(.system(size: 15)).padding(.horizontal, 17).frame(height: 44)
        .background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.12), radius: 7, y: 2)
    }

    private var canAcceptCanvasDrop: Bool {
        switch state.selectedDestination {
        case .area, .project: return true
        case .smart: return false
        }
    }

    private func clearCanvasDragState() {
        state.bridge.activeDragKind = nil
        dropTargetedProjectCardID = nil
        draggedProjectCardID = nil
        isDropTargetedProjectListBottom = false
        draggedTaskRowID = nil
        dropTargetedTaskRowID = nil
        isCanvasDropTargeted = false
    }

    private var showCompletedToggleButton: some View {
        Button {
            state.showCompletedInUserList.toggle()
        } label: {
            Image(systemName: state.showCompletedInUserList ? "checkmark.circle.fill" : "checkmark.circle")
                .font(.system(size: 14))
                .foregroundStyle(state.showCompletedInUserList ? ThingsTheme.logbookGreen : .secondary)
        }
        .buttonStyle(.plain)
        .help(state.showCompletedInUserList ? "隐藏已完成" : "显示已完成")
    }

    // MARK: - Header

    private func headerView() -> some View {
        HStack(spacing: 6) {
            if state.selectedDestination != .smart(.calendar) && state.selectedDestination != .smart(.matrix) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.isSidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("切换清单栏")
                .accessibilityLabel("切换清单栏")
            }

            if case .project(let id) = state.selectedDestination, let list = state.projectList(for: id) {
                ProjectHeaderTitleField(projectList: list) { newTitle in
                    Task { await state.renameProject(listID: list.id, toNewProjectTitle: newTitle) }
                }
                .id(id)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(list.displayTitle)
            } else {
                Text(state.currentTitle)
                    .font(.system(size: 19, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(state.currentTitle)
                if case .smart = state.selectedDestination {
                    smartListStatus()
                }
                Spacer(minLength: 0)
            }

            switch state.selectedDestination {
            case .area(let name):
                listMenu {
                    if let area = state.areaGroup(named: name) {
                        areaActions(area)
                    }
                }
            case .project(let id):
                listMenu {
                    if let list = state.projectList(for: id) {
                        projectActions(list)
                    }
                }
            case .smart(let smart):
                if smart == .calendar { showCompletedToggleButton }
                if smart != .logbook && smart != .trash { refreshButton }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 58)
    }

    @ViewBuilder
    private func smartListStatus() -> some View {
        if case .smart(.today) = state.selectedDestination {
            let overdue = state.overdueCountForToday()
            if overdue > 0 {
                Text("\(overdue) 项逾期")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(ThingsTheme.overdueRed)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(ThingsTheme.overdueRed.opacity(0.11)))
            }
        }
    }

    private var refreshButton: some View {
        Button {
            Task { await state.refresh() }
        } label: {
            if state.isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .help("刷新 Apple 提醒事项")
    }

    private func listMenu<Actions: View>(@ViewBuilder actions: () -> Actions) -> some View {
        Menu {
            Toggle("显示已完成任务", isOn: $state.showCompletedInUserList)
            Button("刷新") { Task { await state.refresh() } }
                .disabled(state.isLoading)
            actions()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("清单选项")
        .accessibilityLabel("清单选项")
    }

    @ViewBuilder
    private func areaActions(_ area: AreaGroup) -> some View {
        let isArchived = state.isAreaArchived(area.name)
        if area.allowsContentModifications {
            Divider()
            if !isArchived {
                Button("添加分组…") {
                    state.newProjectAreaName = area.name
                    state.isNewProjectSheetPresented = true
                }
            }
            Button("编辑清单…") { state.areaBeingEdited = area }
            Button(isArchived ? "取消归档清单" : "归档清单") {
                Task {
                    if isArchived {
                        await state.unarchiveArea(named: area.name)
                    } else {
                        await state.archiveArea(named: area.name)
                    }
                }
            }
            Divider()
            Button(area.projectLists.isEmpty ? "删除清单" : "删除清单（含 \(area.projectLists.count) 个分组）", role: .destructive) {
                Task { await state.deleteArea(named: area.name) }
            }
        }
    }

    @ViewBuilder
    private func projectActions(_ proj: ReminderList) -> some View {
        let areaGroups = state.areaGroups
        let isArchived = state.isProjectArchived(proj)
        let isSomeday = state.isProjectSomeday(proj)
        if proj.hasArea {
            Button("前往清单「\(proj.areaName)」") {
                state.selectedDestination = .area(proj.areaName)
            }
        }
        if proj.allowsContentModifications {
            Divider()
            Button("编辑分组…") { state.projectListBeingEdited = proj }
            if proj.hasArea || !areaGroups.isEmpty {
                Menu("移动到清单") {
                    if proj.hasArea {
                        Button("独立清单") {
                            Task { await state.moveProject(listID: proj.id, toAreaName: nil) }
                        }
                        if areaGroups.contains(where: { $0.name != proj.areaName }) {
                            Divider()
                        }
                    }
                    ForEach(areaGroups) { area in
                        if area.name != proj.areaName {
                            Button(area.name) {
                                Task { await state.moveProject(listID: proj.id, toAreaName: area.name) }
                            }
                        }
                    }
                }
            }
            if !isArchived {
                Button(isSomeday ? "移出某天" : "移到某天") {
                    Task { await state.setProjectSomeday(listID: proj.id, isSomeday: !isSomeday) }
                }
            }
            Button(isArchived ? "取消归档分组" : "归档分组") {
                Task {
                    if isArchived {
                        await state.unarchiveProject(listID: proj.id)
                    } else {
                        await state.archiveProject(listID: proj.id)
                    }
                }
            }
            Divider()
            Button("删除分组", role: .destructive) {
                Task { await state.deleteProject(listID: proj.id) }
            }
        }
    }

    // MARK: - Row Context Hoisting

    private struct TaskRowContext {
        let expandedReminderID: String?
        let inboxListIDs: Set<String>
        let activeSelectedIDs: [String]
        let selectedReminderIDs: Set<String>
        let selectedReminderID: String?
        let activeCategorizedLists: [ReminderList]
        let allKnownTags: [String]
        let commitExpandedTrigger: UUID?
        let checklistAddTrigger: UUID?
        let subtaskAddTrigger: UUID?
        let dateContext: TaskDateFormatter.DateContext
        let visibleIndexByID: [String: Int]

        func isSelected(_ id: String) -> Bool {
            selectedReminderIDs.contains(id) || selectedReminderID == id
        }
    }

    private func makeRowContext(dateContext: TaskDateFormatter.DateContext) -> TaskRowContext {
        let selectedIDSet = state.selectedReminderIDs
        let primarySelectedID = state.selectedReminderID
        let hasSelection = !selectedIDSet.isEmpty || primarySelectedID != nil
        let visibleIndexByID: [String: Int] = {
            guard dropTargetedTaskRowID != nil else { return [:] }
            let ordered = state.visibleOrderedItemIDs(now: dateContext.now, calendar: dateContext.calendar)
            var map: [String: Int] = [:]
            map.reserveCapacity(ordered.count)
            for (idx, id) in ordered.enumerated() {
                map[id] = idx
            }
            return map
        }()
        return TaskRowContext(
            expandedReminderID: state.expandedReminderID,
            inboxListIDs: state.inboxListIDs,
            activeSelectedIDs: hasSelection ? state.activeSelectedIDs : [],
            selectedReminderIDs: selectedIDSet,
            selectedReminderID: primarySelectedID,
            activeCategorizedLists: state.activeCategorizedLists,
            allKnownTags: state.allKnownTags,
            commitExpandedTrigger: state.commitExpandedTrigger,
            checklistAddTrigger: state.checklistAddTrigger,
            subtaskAddTrigger: state.subtaskAddTrigger,
            dateContext: dateContext,
            visibleIndexByID: visibleIndexByID
        )
    }

    @ViewBuilder private func recentHistory(context: TaskRowContext) -> some View {
        let history = state.recentHistory(now: context.dateContext.now, calendar: context.dateContext.calendar)
        if !history.isEmpty {
            Button {
                state.showsRecentHistory.toggle()
                if !state.showsRecentHistory && history.contains(where: { $0.id == state.selectedReminderID }) {
                    state.clearSelection()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: state.showsRecentHistory ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Text("已完成").fontWeight(.semibold)
                    Text("\(history.count)").foregroundStyle(.secondary)
                }.font(.system(size: 14)).padding(.top, 13).padding(.bottom, 5)
            }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
            if state.showsRecentHistory {
                ForEach(state.displayEntries(for: history, includeCompletedChildren: true, allowNesting: false)) { entry in
                    taskEntryRow(entry, showListName: true, context: context)
                }
            }
        }
    }

    // MARK: - Content Routing

    @ViewBuilder
    private func contentForDestination(resolved: ResolvedDestinationData, context: TaskRowContext) -> some View {
        switch resolved {
        case .all(let rawItems):
            let items = rawItems.filter(state.matchesTagFilter)
            if items.isEmpty {
                emptyState(icon: SmartList.all.systemImage, message: SmartList.all.emptyMessage,
                           color: Color(hex: SmartList.all.accentColorHex))
            } else {
                ForEach(state.displayEntries(for: items, includeCompletedChildren: false)) { entry in
                    taskEntryRow(entry, showListName: true, context: context)
                }
            }
        case .tagged(let rawItems):
            let matches = rawItems.filter(state.matchesTagFilter)
            if matches.isEmpty {
                emptyState(icon: "tag", message: "暂无匹配的任务", color: ThingsTheme.accentBlue)
            } else {
                ForEach(state.displayEntries(for: matches, includeCompletedChildren: false, allowNesting: false)) { entry in
                    taskEntryRow(entry, showListName: true, context: context)
                }
            }
        case .inbox(let rawItems):
            let items = rawItems.filter(state.matchesTagFilter)
            flatTaskList(items, showListName: false, context: context)

        case .today(let rawDaytime, let rawEvening):
            let todayEvents = state.visibleCalendarEvents(onDay: context.dateContext.now, calendar: context.dateContext.calendar)
            let daytime = rawDaytime.filter(state.matchesTagFilter)
            let evening = rawEvening.filter(state.matchesTagFilter)
            if todayEvents.isEmpty && daytime.isEmpty && evening.isEmpty && state.recentHistory().isEmpty {
                emptyState(icon: SmartList.today.systemImage, message: SmartList.today.emptyMessage, color: Color(hex: SmartList.today.accentColorHex))
            } else {
                if !todayEvents.isEmpty {
                    CalendarPromptSection(events: todayEvents, day: context.dateContext.now)
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
                        .padding(.bottom, (daytime.isEmpty && evening.isEmpty) ? 2 : 12)
                }
                ForEach(state.displayEntries(for: daytime, includeCompletedChildren: false)) { entry in
                    taskEntryRow(entry, showListName: true, context: context)
                }
                if !evening.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(ThingsTheme.eveningTint)
                        Text("今晚")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(ThingsTheme.eveningTint)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, daytime.isEmpty ? 4 : 20)
                    .padding(.bottom, 6)

                    Divider()
                        .opacity(0.45)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)

                    ForEach(state.displayEntries(for: evening, includeCompletedChildren: false)) { entry in
                        taskEntryRow(entry, showListName: true, context: context)
                    }
                }
            }

        case .upcoming(let rawSections):
            let sections = rawSections
                .map { ReminderSection(id: $0.id, title: $0.title, subtitle: $0.subtitle, accentHex: $0.accentHex, listID: $0.listID, date: $0.date, items: $0.items.filter(state.matchesTagFilter)) }
                .filter { !$0.items.isEmpty }
            let kind: SmartList = state.selectedDestination == .smart(.week) ? .week : .upcoming
            if !sections.isEmpty || state.recentHistory().isEmpty {
                sectionedTaskList(sections, showListName: true, icon: kind.systemImage, emptyMessage: kind.emptyMessage,
                                  color: Color(hex: kind.accentColorHex), context: context)
            }

        case .trash, .abandoned, .calendar, .matrix:
            EmptyView()

        case .anytime(let rawSections):
            let sections = rawSections
                .map { ReminderSection(id: $0.id, title: $0.title, subtitle: $0.subtitle, accentHex: $0.accentHex, listID: $0.listID, items: $0.items.filter(state.matchesTagFilter)) }
                .filter { !$0.items.isEmpty }
            sectionedTaskList(sections, showListName: false, icon: SmartList.anytime.systemImage, emptyMessage: SmartList.anytime.emptyMessage, color: Color(hex: SmartList.anytime.accentColorHex), showProgressPie: true, context: context)

        case .someday(let rawItems):
            somedayContentView(rawItems: rawItems, context: context)

        case .logbook:
            EmptyView()

        case .area(let areaName, let rawDirectTasks):
            areaContentView(areaName: areaName, rawDirectTasks: rawDirectTasks, context: context)

        case .project(_, let rawTasks):
            projectContentView(rawTasks: rawTasks, context: context)
        }
    }

    @ViewBuilder
    private func abandonedContentView(context: TaskRowContext) -> some View {
        let items = state.abandonedReminders().filter(state.matchesTagFilter)
        if items.isEmpty {
            emptyState(
                icon: SmartList.abandoned.systemImage,
                message: SmartList.abandoned.emptyMessage,
                color: Color(hex: SmartList.abandoned.accentColorHex)
            )
        } else {
            ForEach(state.displayEntries(for: items, includeCompletedChildren: false, allowNesting: false)) { entry in
                HStack(spacing: 8) {
                    taskEntryRow(entry, showListName: true, context: context)
                    Button("重新开始") {
                        state.selectSingle(id: entry.item.id)
                        Task { await state.cancelSelected() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("重新开始这条任务")
                }
            }
        }
    }

    @ViewBuilder
    private func logbookContentView(page: LogbookPage, context: TaskRowContext) -> some View {
        if page.sections.isEmpty {
            emptyState(
                icon: SmartList.logbook.systemImage,
                message: SmartList.logbook.emptyMessage,
                color: Color(hex: SmartList.logbook.accentColorHex)
            )
        } else {
            ForEach(page.sections) { section in
                let collapsed = state.collapsedCompletionDays.contains(section.id)
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { state.toggleCompletionDay(section) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 10)
                        Text(section.title).font(.system(size: 14.5, weight: .semibold))
                        Text("\(section.items.count)").font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 3).frame(height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(section.title)，\(section.items.count) 项")
                .accessibilityValue(collapsed ? "已折叠" : "已展开")
                .padding(.top, section.id == page.sections.first?.id ? 0 : 12)

                if !collapsed {
                    ForEach(state.displayEntries(for: section.items, includeCompletedChildren: false, allowNesting: false)) { entry in
                        taskEntryRow(entry, showListName: true, context: context)
                    }
                }
            }
            if page.hasMore {
                Button { state.loadMoreLogbookItems() } label: {
                    Label("查看更多", systemImage: "chevron.down")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("已显示 \(page.displayedCount) 项，还有 \(page.remainingCount) 项")
                .padding(.top, 10)
            }
        }
    }

    @ViewBuilder
    private func somedayContentView(rawItems: [ReminderItem], context: TaskRowContext) -> some View {
        let projects = state.somedayProjectLists
        let items = rawItems.filter(state.matchesTagFilter)
        if projects.isEmpty && items.isEmpty {
            emptyState(
                icon: SmartList.someday.systemImage,
                message: SmartList.someday.emptyMessage,
                color: Color(hex: SmartList.someday.accentColorHex)
            )
        } else {
            if !projects.isEmpty {
                HStack {
                    Text("分组")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(projects.count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 4)

                ForEach(projects) { proj in
                    let progress = state.listProgress(for: proj.id)
                    let openCount = max(0, progress.total - progress.completed)
                    HStack(spacing: 10) {
                        CircularProgressPie(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: proj.colorHex),
                            size: 17,
                            isDashed: true
                        )
                        Text(proj.displayTitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .help(proj.displayTitle)
                        if proj.hasArea {
                            Text(proj.areaName)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.secondary.opacity(0.09)))
                        }
                        Spacer()
                        ProjectProgressBadge(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: proj.colorHex),
                            style: .card
                        )
                        if openCount > 0 {
                            Text("\(openCount)")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(minWidth: 16, alignment: .trailing)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.secondary.opacity(0.045))
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.selectedDestination = .project(proj.id)
                    }
                    .onDrag {
                        state.bridge.activeDragKind = .project
                        draggedProjectCardID = proj.id
                        return NSItemProvider(object: DragPayload.project(proj.id).encoded as NSString)
                    }
                    .contextMenu {
                        if proj.allowsContentModifications {
                            Button("移出某天") {
                                Task { await state.setProjectSomeday(listID: proj.id, isSomeday: false) }
                            }
                        }
                        Button("在新窗口中打开") {
                            openWindow(id: "main", value: WindowOpenRequest(destination: .project(proj.id)))
                        }
                        if proj.allowsContentModifications {
                            Button("归档分组") {
                                Task { await state.archiveProject(listID: proj.id) }
                            }
                            Divider()
                            Button("编辑分组…") {
                                state.projectListBeingEdited = proj
                            }
                            Divider()
                            Button("删除分组", role: .destructive) {
                                Task { await state.deleteProject(listID: proj.id) }
                            }
                        }
                    }
                    .padding(.bottom, 3)
                }
            }

            if !items.isEmpty {
                if !projects.isEmpty {
                    Divider()
                        .opacity(0.45)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                }
                ForEach(state.displayEntries(for: items, includeCompletedChildren: false)) { entry in
                    taskEntryRow(entry, showListName: true, context: context)
                }
            }
        }
    }

    @ViewBuilder
    private func areaContentView(areaName: String, rawDirectTasks: [ReminderItem], context: TaskRowContext) -> some View {
        let areaGroups = state.areaGroups
        let projects = state.visibleGroups(in: areaName)
        let directTasks = rawDirectTasks.filter(state.matchesTagFilter)
        let areaColor = Color(hex: state.currentAccentHex)

        if projects.isEmpty && directTasks.isEmpty {
            emptyState(icon: "folder", message: state.currentEmptyMessage, color: areaColor)
        } else {
            if !projects.isEmpty {
                HStack {
                    Text("分组")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(projects.count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 4)

                ForEach(Array(projects.enumerated()), id: \.element.id) { projIndex, proj in
                    let progress = state.listProgress(for: proj.id)
                    let openCount = max(0, progress.total - progress.completed)
                    let isDropTarget = dropTargetedProjectCardID == proj.id
                    let draggedProject = draggedProjectCardID.flatMap { state.projectList(for: $0) }
                    let isOptionHeld = NSEvent.modifierFlags.contains(.option)
                    let isSameAreaProjectReorder = isDropTarget
                        && draggedProject != nil
                        && draggedProject!.id != proj.id
                        && draggedProject!.areaName.caseInsensitiveCompare(areaName) == .orderedSame
                        && !isOptionHeld
                    let isContentDropTarget = isDropTarget && !isSameAreaProjectReorder
                    let isProjectMoveDown: Bool = {
                        guard isSameAreaProjectReorder,
                              let sourceID = draggedProject?.id,
                              let sourceIndex = projects.firstIndex(where: { $0.id == sourceID }) else {
                            return false
                        }
                        return sourceIndex < projIndex
                    }()
                    let siblingProjects = projects.filter { $0.id != proj.id }
                    HStack(spacing: 10) {
                        CircularProgressPie(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: proj.colorHex),
                            size: 17
                        )
                        Text(proj.displayTitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .help(proj.displayTitle)
                        Spacer()
                        ProjectProgressBadge(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: proj.colorHex),
                            style: .card
                        )
                        if openCount > 0 {
                            Text("\(openCount)")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(minWidth: 16, alignment: .trailing)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(isContentDropTarget ? ThingsTheme.accentBlue.opacity(0.14) : Color.secondary.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(ThingsTheme.accentBlue, lineWidth: isContentDropTarget ? 1.5 : 0)
                    )
                    .overlay(alignment: isProjectMoveDown ? .bottom : .top) {
                        if isSameAreaProjectReorder {
                            Capsule()
                                .fill(ThingsTheme.accentBlue)
                                .frame(height: 2)
                                .padding(.horizontal, 6)
                                .offset(y: isProjectMoveDown ? 2 : -2)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.selectedDestination = .project(proj.id)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .onDrag {
                        state.bridge.activeDragKind = .project
                        draggedProjectCardID = proj.id
                        return NSItemProvider(object: DragPayload.project(proj.id).encoded as NSString)
                    } preview: {
                        HStack(spacing: 6) {
                            CircularProgressPie(
                                completed: progress.completed,
                                total: progress.total,
                                color: Color(hex: proj.colorHex),
                                size: 13,
                                isDecorative: true
                            )
                            Text(proj.displayTitle)
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.canvasBackground))
                    }
                    .dropDestination(for: String.self) { payloads, _ in
                        defer { clearCanvasDragState() }
                        guard let raw = payloads.first, let payload = DragPayload.parse(raw) else { return false }
                        switch payload {
                        case .project(let sourceID):
                            guard sourceID != proj.id, let source = state.projectList(for: sourceID) else {
                                return false
                            }
                            if source.areaName.caseInsensitiveCompare(areaName) == .orderedSame {
                                if NSEvent.modifierFlags.contains(.option) {
                                    Task { @MainActor in
                                        await state.handleDrop(payload, ontoProject: proj.id)
                                    }
                                } else {
                                    state.reorderProject(moving: sourceID, to: proj.id, inArea: areaName)
                                }
                            } else {
                                Task { @MainActor in
                                    await state.moveProject(listID: sourceID, toAreaName: areaName)
                                    state.reorderProject(moving: sourceID, to: proj.id, inArea: areaName)
                                }
                            }
                            return true
                        case .tasks:
                            Task { @MainActor in
                                await state.handleDrop(payload, ontoProject: proj.id)
                            }
                            return true
                        }
                    } isTargeted: { targeted in
                        if targeted {
                            guard draggedProjectCardID != proj.id else {
                                if dropTargetedProjectCardID == proj.id { dropTargetedProjectCardID = nil }
                                return
                            }
                            dropTargetedProjectCardID = proj.id
                        } else if dropTargetedProjectCardID == proj.id {
                            dropTargetedProjectCardID = nil
                        }
                    }
                    .contextMenu {
                        Button("在新窗口中打开") {
                            openWindow(id: "main", value: WindowOpenRequest(destination: .project(proj.id)))
                        }
                        let isProjArchived = state.isProjectArchived(proj)
                        if proj.allowsContentModifications && !isProjArchived {
                            Button("移到某天") {
                                Task { await state.setProjectSomeday(listID: proj.id, isSomeday: true) }
                            }
                            if !siblingProjects.isEmpty {
                                Menu("合并到分组") {
                                    ForEach(siblingProjects) { target in
                                        Button(target.displayTitle) {
                                            state.requestMergeProject(sourceListID: proj.id, into: target.id)
                                        }
                                    }
                                }
                            }
                        }
                        if proj.allowsContentModifications {
                            Button(isProjArchived ? "取消归档分组" : "归档分组") {
                                Task {
                                    if isProjArchived {
                                        await state.unarchiveProject(listID: proj.id)
                                    } else {
                                        await state.archiveProject(listID: proj.id)
                                    }
                                }
                            }
                        }
                        if proj.allowsContentModifications || areaGroups.count > 1 {
                            Menu("移动到清单") {
                                if proj.allowsContentModifications && proj.hasArea {
                                    Button("独立清单") {
                                        Task { await state.moveProject(listID: proj.id, toAreaName: nil) }
                                    }
                                    if areaGroups.contains(where: { $0.name != proj.areaName }) {
                                        Divider()
                                    }
                                }
                                ForEach(areaGroups) { area in
                                    if area.name != proj.areaName {
                                        Button(area.name) {
                                            Task { await state.moveProject(listID: proj.id, toAreaName: area.name) }
                                        }
                                    }
                                }
                            }
                        }
                        if proj.allowsContentModifications {
                            Button("编辑分组…") {
                                state.projectListBeingEdited = proj
                            }
                            Divider()
                            Button("删除分组", role: .destructive) {
                                Task { await state.deleteProject(listID: proj.id) }
                            }
                        }
                    }
                    .padding(.bottom, 3)
                    let tasks = state.projectTasks(for: proj.id, includeCompleted: state.showCompletedInUserList)
                        .filter(state.matchesTagFilter)
                    ForEach(state.displayEntries(for: tasks, includeCompletedChildren: state.showCompletedInUserList)) { entry in
                        taskEntryRow(entry, showListName: false, context: context)
                    }
                }

                if projects.count > 1 {
                    let lastProjectID = projects.last?.id
                    Color.clear
                        .frame(height: 10)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .top) {
                            if isDropTargetedProjectListBottom {
                                Capsule()
                                    .fill(ThingsTheme.accentBlue)
                                    .frame(height: 2)
                                    .padding(.horizontal, 6)
                                    .offset(y: 1)
                            }
                        }
                        .dropDestination(for: String.self) { payloads, _ in
                            defer { clearCanvasDragState() }
                            guard let raw = payloads.first,
                                  let payload = DragPayload.parse(raw),
                                  case .project(let sourceID) = payload,
                                  let source = state.projectList(for: sourceID),
                                  source.areaName.caseInsensitiveCompare(areaName) == .orderedSame,
                                  sourceID != lastProjectID else {
                                return false
                            }
                            state.reorderProject(id: sourceID, beforeID: nil, inArea: areaName)
                            return true
                        } isTargeted: { targeted in
                            if targeted,
                               let sourceID = draggedProjectCardID,
                               let source = state.projectList(for: sourceID),
                               source.areaName.caseInsensitiveCompare(areaName) == .orderedSame,
                               sourceID != lastProjectID {
                                isDropTargetedProjectListBottom = true
                            } else if isDropTargetedProjectListBottom {
                                isDropTargetedProjectListBottom = false
                            }
                        }
                }
            }

            if !directTasks.isEmpty {
                if !projects.isEmpty {
                    Text("未分组")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                }
                ForEach(state.displayEntries(for: directTasks, includeCompletedChildren: state.showCompletedInUserList)) { entry in
                    taskEntryRow(entry, showListName: false, context: context)
                }
            }
        }
    }

    @ViewBuilder
    private func projectContentView(rawTasks: [ReminderItem], context: TaskRowContext) -> some View {
        let tasks = rawTasks.filter(state.matchesTagFilter)
        let accent = Color(hex: state.currentAccentHex)

        if tasks.isEmpty {
            emptyState(icon: "checklist", message: state.currentEmptyMessage, color: accent)
        } else {
            ForEach(state.displayEntries(for: tasks, includeCompletedChildren: state.showCompletedInUserList)) { entry in
                taskEntryRow(entry, showListName: false, context: context)
            }
        }
    }

    @ViewBuilder
    private func flatTaskList(_ items: [ReminderItem], showListName: Bool, context: TaskRowContext) -> some View {
        if items.isEmpty {
            emptyState(
                icon: iconForCurrentDestination,
                message: state.currentEmptyMessage,
                color: Color(hex: state.currentAccentHex)
            )
        } else {
            ForEach(state.displayEntries(for: items, includeCompletedChildren: false)) { entry in
                taskEntryRow(entry, showListName: showListName, context: context)
            }
        }
    }

    @ViewBuilder
    private func sectionedTaskList(
        _ sections: [ReminderSection],
        showListName: Bool,
        icon: String,
        emptyMessage: String,
        color: Color,
        showProgressPie: Bool = false,
        context: TaskRowContext
    ) -> some View {
        if sections.isEmpty {
            emptyState(icon: icon, message: emptyMessage, color: color)
        } else {
            let cal = Calendar.current
            let sectionDates = sections.compactMap(\.date)
            let groupedEvents = sectionDates.isEmpty ? [:] : state.calendarEventsGroupedByDay(forDays: sectionDates, calendar: cal)

            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                let progress: (completed: Int, total: Int)? = showProgressPie ? section.listID.map { state.listProgress(for: $0) } : nil

                HStack(spacing: 8) {
                    if let progress {
                        CircularProgressPie(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: section.accentHex ?? "#509CFF"),
                            size: 14
                        )
                    }

                    Text(section.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)

                    if let progress {
                        ProjectProgressBadge(
                            completed: progress.completed,
                            total: progress.total,
                            color: Color(hex: section.accentHex ?? "#509CFF"),
                            style: .compact
                        )
                    }

                    if let subtitle = section.subtitle {
                        Text(subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text("\(section.items.count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.top, index == 0 ? 4 : 20)
                .padding(.bottom, 4)

                Divider()
                    .opacity(0.4)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 2)

                if let sectionDate = section.date,
                   let dayEvents = groupedEvents[cal.startOfDay(for: sectionDate)],
                   !dayEvents.isEmpty {
                    CalendarPromptSection(events: dayEvents, day: sectionDate, compact: true)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                }

                ForEach(state.displayEntries(for: section.items, includeCompletedChildren: false, allowNesting: state.selectedDestination != .smart(.week))) { entry in
                    taskEntryRow(entry, showListName: showListName, context: context)
                }
            }
        }
    }

    private func taskEntryRow(_ entry: TaskDisplayEntry, showListName: Bool, context: TaskRowContext) -> some View {
        let item = entry.item
        let hasExpandedOther = context.expandedReminderID != nil && context.expandedReminderID != item.id
        let isUnfiled = context.inboxListIDs.contains(item.listID)
        let isDropTarget = dropTargetedTaskRowID == item.id
        let isNestDropTarget = isDropTarget && NSEvent.modifierFlags.contains(.option)
        let isReorderDropTarget = isDropTarget && !isNestDropTarget
        let isTaskMoveDown: Bool = {
            guard isReorderDropTarget,
                  let draggedID = draggedTaskRowID ?? (context.activeSelectedIDs.count == 1 ? context.activeSelectedIDs.first : nil),
                  let sourceIdx = context.visibleIndexByID[draggedID],
                  let targetIdx = context.visibleIndexByID[item.id] else {
                return false
            }
            return sourceIdx < targetIdx
        }()
        let itemIsSelected = context.isSelected(item.id)
        let dragIDs = (itemIsSelected && context.activeSelectedIDs.count > 1)
            ? context.activeSelectedIDs
            : [item.id]
        let isExpanded = context.expandedReminderID == item.id
        let parentBreadcrumb = entry.isNestedUnderParent ? nil : entry.parentReminder?.title
        let loadedSubtasks = isExpanded ? state.directSubtasks(of: item.id, includeCompleted: true) : []
        return TaskRowView(
            item: item,
            parentList: state.list(for: item.listID),
            showListName: showListName && !isUnfiled,
            inCompletionHistory: state.selectedDestination == .smart(.logbook),
            isSelected: itemIsSelected,
            isExpanded: isExpanded,
            isNewEntry: state.newEntryID == item.id,
            isDimmed: hasExpandedOther,
            allLists: context.activeCategorizedLists,
            knownTags: context.allKnownTags,
            dragPayloadIDs: dragIDs,
            commitExpandedTrigger: context.commitExpandedTrigger,
            checklistAddTrigger: context.checklistAddTrigger,
            subtaskAddTrigger: context.subtaskAddTrigger,
            nestingDepth: entry.depth,
            dateContext: context.dateContext,
            parentBreadcrumbTitle: parentBreadcrumb,
            subtaskProgress: (completed: entry.completedSubtaskCount, total: entry.subtaskCount),
            isSubtasksCollapsed: entry.isSubtasksCollapsed,
            subtasks: loadedSubtasks,
            onSelect: {
                if state.expandedReminderID != nil && state.expandedReminderID != item.id {
                    state.expandedReminderID = nil
                }
                state.selectSingle(id: item.id)
            },
            onToggleSelect: {
                state.toggleSelection(id: item.id)
            },
            onRangeSelect: {
                state.extendSelection(to: item.id)
            },
            onExpand: {
                state.selectSingle(id: item.id)
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    state.expandedReminderID = item.id
                }
            },
            onCollapseAndSave: { updated in
                withAnimation(.easeOut(duration: 0.16)) {
                    if state.expandedReminderID == item.id {
                        state.expandedReminderID = nil
                    }
                }
                guard updated != item else { return }
                Task { await state.saveItem(updated) }
            },
            onToggleComplete: {
                Task { await state.toggleComplete(id: item.id) }
            },
            onCancelTask: {
                state.selectSingle(id: item.id)
                Task { await state.cancelSelected() }
            },
            onDelete: {
                Task { await state.deleteItem(id: item.id) }
            },
            onMove: { targetListID in
                Task { await state.moveItem(id: item.id, toListID: targetListID) }
            },
            onMoveToUnfiled: {
                Task { await state.moveTasks([item.id], to: .unfiled) }
            },
            onConvertToProject: { latest in
                Task { _ = await state.convertReminderToProject(id: item.id, draftOverride: latest) }
            },
            onToggleSubtasksCollapsed: {
                withAnimation(.easeOut(duration: 0.14)) {
                    state.toggleSubtasksCollapsed(for: item.id)
                }
            },
            onCreateSubtask: { title in
                Task { _ = await state.createSubtask(title: title, parentID: item.id) }
            },
            onToggleSubtaskComplete: { subID in
                Task { await state.toggleComplete(id: subID) }
            },
            onOpenSubtask: { subID in
                state.selectSingle(id: subID)
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    state.expandedReminderID = subID
                }
            },
            onDetachSubtask: { subID in
                Task { await state.setParentReminder(childIDs: [subID], parentID: nil) }
            },
            onDeleteSubtask: { subID in
                Task { await state.deleteItem(id: subID) }
            },
            onDetachFromParent: {
                Task { await state.setParentReminder(childIDs: [item.id], parentID: nil) }
            },
            onNavigateToParent: {
                state.navigateToParent(of: item.id)
            },
            onRequestAddSubtask: {
                state.selectSingle(id: item.id)
                state.requestAddSubtaskToSelected()
            },
            onDragStart: {
                draggedTaskRowID = item.id
                state.bridge.activeDragKind = .tasks
            },
            onPopoverStateChange: { open in
                state.isRowPopoverPresented = open
            }
        )
        .modifier(TaskMenuAnchor(id: item.id))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ThingsTheme.accentBlue, lineWidth: isNestDropTarget ? 1.5 : 0)
                .allowsHitTesting(false)
        )
        .overlay(alignment: isTaskMoveDown ? .bottom : .top) {
            if isReorderDropTarget {
                Rectangle()
                    .fill(ThingsTheme.accentBlue)
                    .frame(height: 2)
                    .padding(.horizontal, 10)
                    .offset(y: isTaskMoveDown ? 1 : -1)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: String.self) { payloads, _ in
            defer { clearCanvasDragState() }
            guard let raw = payloads.first,
                  let payload = DragPayload.parse(raw),
                  case .tasks(let ids) = payload,
                  let firstID = ids.first else {
                return false
            }
            if ids.count == 1 && firstID == item.id { return false }
            if NSEvent.modifierFlags.contains(.option) {
                Task { @MainActor in
                    await state.setParentReminder(childIDs: ids, parentID: item.id)
                }
                return true
            }
            switch state.selectedDestination {
            case .project(let listID):
                Task { @MainActor in
                    let needsMove = ids.contains { state.reminder(for: $0)?.listID != listID }
                    if needsMove {
                        await state.handleDrop(payload, ontoProject: listID)
                    }
                    for id in ids where id != item.id {
                        state.reorderTask(id: id, beforeID: item.id)
                    }
                }
                return true
            case .area(let areaName):
                if state.projectList(for: item.listID) != nil {
                    Task { @MainActor in
                        if ids.contains(where: { state.reminder(for: $0)?.listID != item.listID }) {
                            guard await state.handleDrop(payload, ontoProject: item.listID) else { return }
                        }
                        for id in ids where id != item.id {
                            state.reorderTask(id: id, beforeID: item.id, inBucket: SidebarDestination.project(item.listID).id)
                        }
                    }
                    return true
                }
                let directIDs = Set(state.areaGroup(named: areaName)?.directLists.map(\.id) ?? [])
                Task { @MainActor in
                    let needsMove = ids.contains { id in
                        guard let r = state.reminder(for: id) else { return false }
                        return !directIDs.contains(r.listID)
                    }
                    if needsMove {
                        await state.handleDrop(payload, ontoArea: areaName)
                    }
                    for id in ids where id != item.id {
                        state.reorderTask(id: id, beforeID: item.id)
                    }
                }
                return true
            default:
                for id in ids where id != item.id {
                    state.reorderTask(id: id, beforeID: item.id)
                }
                return true
            }
        } isTargeted: { targeted in
            if targeted {
                guard state.bridge.activeDragKind != .project,
                      draggedProjectCardID == nil,
                      draggedTaskRowID != item.id else {
                    if dropTargetedTaskRowID == item.id { dropTargetedTaskRowID = nil }
                    return
                }
                dropTargetedTaskRowID = item.id
            } else if dropTargetedTaskRowID == item.id {
                dropTargetedTaskRowID = nil
            }
        }
    }

    private var iconForCurrentDestination: String {
        switch state.selectedDestination {
        case .smart(let smart): return smart.systemImage
        case .area: return "folder"
        case .project: return "checklist"
        }
    }

    private func emptyState(icon: String, message: String, color: Color) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(color.opacity(0.32))
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            if state.selectedDestination != .smart(.logbook) && state.selectedDestination != .smart(.abandoned) {
                Button("新建待办事项") {
                    Task { await state.requestTaskEntry() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(ThingsTheme.accentBlue)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 110)
    }

    // Keep keyboard commands anchored to the header, including in narrow windows.
    private func headerWithSelectionPopovers(selectedIDs: [String]) -> some View {
        let selected = state.reminder(for: selectedIDs.first)
        return headerView()
            .popover(isPresented: $state.isWhenPopoverForSelectionPresented, arrowEdge: .top) {
                if let selected {
                    WhenPopoverView(
                        item: selected,
                        initialFocusRecurrence: state.focusRecurrenceInWhenPopover,
                        initialFocusDeadline: state.focusDeadlineInWhenPopover
                    ) { due, hasTime, deadline, isEvening, isSomeday, rule in
                        let targetIDs = state.activeSelectedIDs
                        Task {
                            await state.scheduleItems(
                                ids: targetIDs,
                                dueDate: due,
                                hasDueTime: hasTime,
                                isEvening: isEvening,
                                isSomeday: isSomeday,
                                recurrenceRule: rule,
                                deadlineDate: deadline
                            )
                        }
                    } onDismiss: {
                        state.focusRecurrenceInWhenPopover = false
                        state.focusDeadlineInWhenPopover = false
                        state.isWhenPopoverForSelectionPresented = false
                    }
                }
            }
            .popover(isPresented: $state.isTagsPopoverForSelectionPresented, arrowEdge: .top) {
                SelectionTagsPopoverView(state: state) {
                    state.isTagsPopoverForSelectionPresented = false
                }
            }
            .popover(isPresented: $state.isMovePopoverForSelectionPresented, arrowEdge: .top) {
                MovePopoverView(state: state, ids: selectedIDs) {
                    state.isMovePopoverForSelectionPresented = false
                }
            }
    }

    // MARK: - Undo Toast

    private func toastBanner(_ toast: UndoToast) -> some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(.system(size: 12.5))
                .foregroundStyle(.white)
            if toast.canUndo {
                Button("撤销") {
                    Task { await state.undoToastAction() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(hex: "#7FB9FF"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.84))
                .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)
        )
    }
}
