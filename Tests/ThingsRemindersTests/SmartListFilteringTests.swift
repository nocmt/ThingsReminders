import Foundation
import Testing
@testable import ThingsRemindersCore

final class MockRemindersStore: RemindersStoreProtocol {
    var auth: RemindersAuthState = .fullAccess
    var calendarAuth: CalendarAuthState = .notDetermined
    var lists: [ReminderList] = []
    var reminders: [ReminderItem] = []
    var systemCalendars: [SystemCalendarInfo] = []
    var calendarEvents: [CalendarEventItem] = []
    var fetchCount: Int = 0
    var updateCallCount: Int = 0
    var deleteCallCount: Int = 0

    var failFetchError: Error?
    var failCreateError: Error?
    var failUpdateIDs: Set<String> = []
    var failUpdateError: Error?
    var failDeleteIDs: Set<String> = []
    var failDeleteError: Error?
    var failRenameListIDs: Set<String> = []
    var failRenameListError: Error?
    var failDeleteListIDs: Set<String> = []
    var failDeleteListError: Error?

    private var observers: [UUID: @Sendable () -> Void] = [:]
    var activeObserverCount: Int { observers.count }

    func authorizationState() -> RemindersAuthState { auth }
    func requestAccess() async throws -> Bool { auth == .fullAccess }
    func fetchLists() async -> [ReminderList] { lists }
    func fetchAllReminders() async throws -> [ReminderItem] {
        fetchCount += 1
        if let failFetchError { throw failFetchError }
        return reminders
    }

    func createReminder(_ draft: ReminderDraft) async throws -> ReminderItem {
        if let failCreateError { throw failCreateError }
        let item = ReminderItem(
            id: UUID().uuidString,
            parentReminderID: draft.parentReminderID,
            listID: draft.listID ?? lists.first?.id ?? "inbox",
            title: draft.title,
            notesBody: draft.notesBody,
            checklist: draft.checklist,
            tags: draft.tags,
            dueDate: draft.dueDate,
            hasDueTime: draft.hasDueTime,
            startDate: draft.startDate,
            deadlineDate: draft.deadlineDate,
            isCompleted: draft.isCompleted,
            completionDate: draft.completionDate,
            creationDate: Date(),
            priority: draft.priority,
            recurrenceRule: draft.recurrenceRule,
            url: draft.url
        )
        reminders.append(item)
        simulateExternalChange()
        return item
    }

    func updateReminder(_ item: ReminderItem) async throws -> ReminderItem {
        updateCallCount += 1
        if failUpdateIDs.contains(item.id), let failUpdateError {
            throw failUpdateError
        }
        if let failUpdateError, failUpdateIDs.isEmpty {
            throw failUpdateError
        }
        if let idx = reminders.firstIndex(where: { $0.id == item.id }) {
            reminders[idx] = item
        }
        simulateExternalChange()
        return item
    }

    func deleteReminder(id: String) async throws {
        deleteCallCount += 1
        if failDeleteIDs.contains(id), let failDeleteError {
            throw failDeleteError
        }
        if let failDeleteError, failDeleteIDs.isEmpty {
            throw failDeleteError
        }
        reminders.removeAll { $0.id == id }
        simulateExternalChange()
    }

    func createList(title: String, colorHex: String) async throws -> ReminderList {
        let list = ReminderList(id: UUID().uuidString, title: title, colorHex: colorHex)
        lists.append(list)
        simulateExternalChange()
        return list
    }

    func renameList(id: String, title: String, colorHex: String) async throws {
        if failRenameListIDs.contains(id), let failRenameListError {
            throw failRenameListError
        }
        if let failRenameListError, failRenameListIDs.isEmpty {
            throw failRenameListError
        }
        if let idx = lists.firstIndex(where: { $0.id == id }) {
            lists[idx].title = title
            lists[idx].colorHex = colorHex
        }
        simulateExternalChange()
    }

    func deleteList(id: String) async throws {
        if failDeleteListIDs.contains(id), let failDeleteListError {
            throw failDeleteListError
        }
        if let failDeleteListError, failDeleteListIDs.isEmpty {
            throw failDeleteListError
        }
        lists.removeAll { $0.id == id }
        reminders.removeAll { $0.listID == id }
        simulateExternalChange()
    }

    func relocateListToBottom(id: String, newTitle: String, colorHex: String) async throws -> ReminderList {
        if failRenameListIDs.contains(id), let failRenameListError {
            throw failRenameListError
        }
        if failDeleteListIDs.contains(id), let failDeleteListError {
            throw failDeleteListError
        }
        guard let oldIndex = lists.firstIndex(where: { $0.id == id }) else {
            throw RemindersStoreError.listNotFound(id)
        }
        let old = lists[oldIndex]
        guard old.allowsContentModifications else {
            throw RemindersStoreError.listNotModifiable
        }
        let relocated = ReminderList(
            id: "relocated-\(UUID().uuidString)",
            title: newTitle,
            sourceTitle: old.sourceTitle,
            colorHex: colorHex,
            isDefault: old.isDefault,
            allowsContentModifications: old.allowsContentModifications
        )
        lists.remove(at: oldIndex)
        lists.append(relocated)
        for i in reminders.indices where reminders[i].listID == id {
            reminders[i].listID = relocated.id
        }
        simulateExternalChange()
        return relocated
    }

    @discardableResult
    func startObservingChanges(_ onChange: @escaping @Sendable () -> Void) -> UUID {
        let token = UUID()
        observers[token] = onChange
        return token
    }

    func stopObservingChanges(_ token: UUID) {
        observers.removeValue(forKey: token)
    }

    func calendarAuthorizationState() -> CalendarAuthState { calendarAuth }

    func requestCalendarAccess() async throws -> Bool {
        calendarAuth == .fullAccess
    }

    func fetchSystemCalendars() async -> [SystemCalendarInfo] {
        calendarAuth == .fullAccess ? systemCalendars : []
    }

    func fetchCalendarEvents(from startDate: Date, to endDate: Date) async throws -> [CalendarEventItem] {
        guard calendarAuth == .fullAccess else { return [] }
        return calendarEvents.filter { event in
            event.startDate < endDate && event.endDate >= startDate
        }
    }

    func simulateExternalChange() {
        for handler in observers.values {
            handler()
        }
    }
}

@MainActor
@Suite("SmartList Filtering Tests")
struct SmartListFilteringTests {
    private let calendar: Calendar
    private let now: Date

    init() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        self.calendar = cal
        self.now = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10, minute: 0))!
    }

    private func makeLoadedState() async -> AppState {
        let inboxList = ReminderList(id: "inbox", title: "提醒事项", colorHex: "#509CFF", isDefault: true)
        let chineseInbox = ReminderList(id: "inbox-zh", title: "收件箱", colorHex: "#2D8CFF", isDefault: false)
        let workList = ReminderList(id: "work", title: "工作", colorHex: "#34A853", isDefault: false)

        let overdue = ReminderItem(
            id: "r1",
            listID: "work",
            title: "逾期报销",
            dueDate: calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now))!
        )
        let todayDay = ReminderItem(
            id: "r2",
            listID: "inbox",
            title: "写周报",
            tags: ["写作"],
            dueDate: calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 14, minute: 0))!,
            hasDueTime: true
        )
        let todayEvening = ReminderItem(
            id: "r3",
            listID: "inbox",
            title: "健身",
            dueDate: calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 19, minute: 30))!,
            hasDueTime: true
        )
        let todayEveningByTag = ReminderItem(
            id: "r4",
            listID: "work",
            title: "看书",
            tags: ["今晚"],
            dueDate: calendar.startOfDay(for: now)
        )
        let tomorrow = ReminderItem(
            id: "r5",
            listID: "work",
            title: "设计评审",
            dueDate: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        )
        let nextMonth = ReminderItem(
            id: "r6",
            listID: "work",
            title: "年度规划",
            dueDate: calendar.date(from: DateComponents(year: 2027, month: 1, day: 15))!
        )
        let someday = ReminderItem(
            id: "r7",
            listID: "inbox",
            title: "学吉他",
            tags: ["someday"]
        )
        let completedToday = ReminderItem(
            id: "r8",
            listID: "work",
            title: "提交PR",
            isCompleted: true,
            completionDate: now
        )
        let completedEarlier = ReminderItem(
            id: "r9",
            listID: "work",
            title: "旧任务",
            isCompleted: true,
            completionDate: calendar.date(byAdding: .day, value: -10, to: now)!
        )
        let unfiledInbox = ReminderItem(
            id: "r10",
            listID: "inbox-zh",
            title: "买电池"
        )
        let explicitAnytime = ReminderItem(
            id: "r11",
            listID: "inbox",
            title: "整理桌面",
            tags: ["anytime"]
        )

        let mockStore = MockRemindersStore()
        mockStore.lists = [inboxList, chineseInbox, workList]
        mockStore.reminders = [
            overdue, todayDay, todayEvening, todayEveningByTag,
            tomorrow, nextMonth, someday, completedToday, completedEarlier,
            unfiledInbox, explicitAnytime
        ]
        let state = AppState(store: mockStore)
        await state.bootstrap()
        return state
    }

    @Test func inboxExcludesDatedCategorizedAnytimeSomedayAndCompleted() async {
        let state = await makeLoadedState()
        let ids = Set(state.inboxReminders(now: now, calendar: calendar).map(\.id))
        #expect(ids == ["r10"])
        #expect(state.categorizedLists.map(\.id) == ["work"])
        #expect(state.primaryInboxList?.id == "inbox-zh")
    }

    @Test func automaticInboxPoolMatchesDefaultAndNamedInboxLists() async {
        let state = await makeLoadedState()
        #expect(state.inboxListIDs == ["inbox", "inbox-zh"])
        #expect(state.primaryInboxList?.id == "inbox-zh")
        #expect(state.areaGroups.map(\.name) == ["工作"])
    }

    @Test func reminderListParsesAreaAndProjectTitles() {
        let parsed1 = ReminderList.parseAreaAndProject(from: "工作/项目1")
        #expect(parsed1?.area == "工作")
        #expect(parsed1?.project == "项目1")

        let parsed2 = ReminderList.parseAreaAndProject(from: "学习 ／ Swift 进阶")
        #expect(parsed2?.area == "学习")
        #expect(parsed2?.project == "Swift 进阶")

        let parsedNested = ReminderList.parseAreaAndProject(from: "工作/Q4/发布")
        #expect(parsedNested?.area == "工作")
        #expect(parsedNested?.project == "Q4/发布")

        #expect(ReminderList.parseAreaAndProject(from: "工作") == nil)
        #expect(ReminderList.parseAreaAndProject(from: "/无分区") == nil)
        #expect(ReminderList.parseAreaAndProject(from: "无项目/") == nil)
        #expect(ReminderList.parseAreaAndProject(from: "  /  ") == nil)

        #expect(ReminderList.formattedProjectListTitle(area: "工作/日常", project: "项目1") == "工作-日常/项目1")
    }

    @Test func todaySplitsDaytimeOverdueAndEvening() async {
        let state = await makeLoadedState()
        let daytime = state.todayDaytimeReminders(now: now, calendar: calendar)
        #expect(daytime.map(\.id) == ["r1", "r2"])

        let evening = Set(state.todayEveningReminders(now: now, calendar: calendar).map(\.id))
        #expect(evening == ["r3", "r4"])
        #expect(state.overdueCountForToday(now: now, calendar: calendar) == 1)
    }

    @Test func upcomingGroupsNextWeekAndLaterMonths() async {
        let state = await makeLoadedState()
        let sections = state.upcomingSections(now: now, calendar: calendar)
        #expect(sections.count == 2)
        #expect(sections[0].title == "明天")
        #expect(sections[0].items.map(\.id) == ["r5"])
        #expect(sections[1].title == "2027年1月")
        #expect(sections[1].items.map(\.id) == ["r6"])
    }

    @Test func anytimeIncludesUnfiledAndExcludesUpcomingCompletedAndSomeday() async {
        let state = await makeLoadedState()
        let sections = state.anytimeSections(now: now, calendar: calendar)
        #expect(sections.count == 2)
        let unfiledSection = sections.first { $0.id == "anytime:unfiled" }
        #expect(Set(unfiledSection?.items.map(\.id) ?? []) == ["r2", "r3", "r10", "r11"])
        let workSection = sections.first { $0.id == "anytime:area:工作" }
        #expect(Set(workSection?.items.map(\.id) ?? []) == ["r1", "r4"])
    }

    @Test func somedayAndLogbook() async {
        let state = await makeLoadedState()
        #expect(state.somedayReminders().map(\.id) == ["r7"])

        let logSections = state.logbookSections(now: now, calendar: calendar)
        #expect(logSections.count == 2)
        #expect(logSections[0].title == "今天，周一")
        #expect(logSections[0].items.map(\.id) == ["r8"])
        #expect(logSections[1].title == "2026年12月18日，周五")
        #expect(logSections[1].items.map(\.id) == ["r9"])
    }

    @Test func listProgressPie() async {
        let state = await makeLoadedState()
        let workProgress = state.listProgress(for: "work")
        #expect(workProgress.completed == 2)
        #expect(workProgress.total == 6)
    }

    @Test func toggleCompleteAndUndo() async {
        let state = await makeLoadedState()
        await state.toggleComplete(id: "r2")
        #expect(state.reminder(for: "r2")?.isCompleted == true)
        #expect(state.toast != nil)

        await state.undoToastAction()
        #expect(state.reminder(for: "r2")?.isCompleted == false)
    }

    @Test func scheduleAndMoveMutations() async {
        let state = await makeLoadedState()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        await state.scheduleItem(id: "r7", dueDate: tomorrow, hasDueTime: false, isEvening: false, isSomeday: false, recurrence: .weekly)
        let updated = state.reminder(for: "r7")
        #expect(updated?.dueDate == tomorrow)
        #expect(updated?.isSomeday == false)
        #expect(updated?.recurrence == .weekly)

        await state.moveItem(id: "r7", toListID: "work")
        #expect(state.reminder(for: "r7")?.listID == "work")
    }

    @Test func quickFindMatchesListsTagsAndReminders() async {
        let state = await makeLoadedState()
        let matches = state.quickFindResults(query: "设计")
        #expect(matches.contains {
            if case .reminder(let item, _, _) = $0 { return item.id == "r5" }
            return false
        })

        let tagMatches = state.quickFindResults(query: "写作")
        #expect(tagMatches.contains {
            if case .tag(let tag, let count) = $0 { return tag == "写作" && count == 1 }
            return false
        })
    }

    @Test func dragPayloadRoundTripAndInvalidInput() {
        let tasks = DragPayload.tasks(["a", "b", "c"])
        #expect(DragPayload.parse(tasks.encoded) == tasks)

        let project = DragPayload.project("list-123")
        #expect(DragPayload.parse(project.encoded) == project)

        #expect(DragPayload.parse("random-text") == nil)
        #expect(DragPayload.parse("things-tasks:") == nil)
        #expect(DragPayload.parse("things-project:   ") == nil)
    }

    @Test func dropHandlersForTasksProjectsAndMerge() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "p1", title: "工作/项目A"),
            ReminderList(id: "p2", title: "工作/项目B"),
            ReminderList(id: "p3", title: "生活/阅读"),
        ]
        store.reminders = [
            ReminderItem(id: "t1", listID: "inbox", title: "待整理"),
            ReminderItem(id: "t2", listID: "p1", title: "A的任务1"),
            ReminderItem(id: "t3", listID: "p1", title: "A的任务2", isCompleted: true),
            ReminderItem(id: "t4", listID: "p2", title: "B的任务"),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        // Progress percentage calculation
        #expect(state.listCompletionPercentage(for: "p1") == 50)
        #expect(state.listCompletionPercentage(for: "p3") == 0)

        // Drop task onto Area
        let movedToArea = await state.handleDrop(.tasks(["t1"]), ontoArea: "生活")
        #expect(movedToArea)
        #expect(state.areaGroup(named: "生活")?.directList != nil)

        // Drop task onto Smart List (.today)
        let movedToday = await state.handleDrop(.tasks(["t1"]), ontoSmartList: .today, now: now, calendar: calendar)
        #expect(movedToday)
        #expect(state.reminder(for: "t1")?.isDueToday(now: now, calendar: calendar) == true)

        // Drop project onto different Area -> moves prefix
        let movedProjArea = await state.handleDrop(.project("p3"), ontoArea: "工作")
        #expect(movedProjArea)
        #expect(state.projectList(for: "p3")?.title == "工作/阅读")

        // Drop project onto sibling project in same Area -> prompts confirmation, then merges on confirm
        let requestedMerge = await state.handleDrop(.project("p1"), ontoProject: "p2")
        #expect(requestedMerge)
        #expect(state.pendingMergeRequest?.sourceListID == "p1")
        #expect(state.pendingMergeRequest?.targetListID == "p2")
        #expect(state.projectList(for: "p1") != nil)

        await state.confirmPendingMerge()
        #expect(state.pendingMergeRequest == nil)
        #expect(state.projectList(for: "p1") == nil)
        #expect(state.reminder(for: "t2")?.listID == "p2")
        #expect(state.reminder(for: "t3")?.listID == "p2")
        #expect(state.listCompletionPercentage(for: "p2") == 33)
    }

    @Test func calendarQueriesRescheduleAndMultiWindowSync() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        let timedDue = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15, minute: 30))!
        store.reminders = [
            ReminderItem(id: "c1", listID: "work", title: "下午会议", dueDate: timedDue, hasDueTime: true),
        ]
        let win1 = AppState(store: store, initialDestination: .smart(.calendar))
        let win2 = AppState(store: store, initialDestination: .area("工作"))
        await win1.bootstrap()
        await win2.bootstrap()

        // Windows keep independent navigation destinations
        #expect(win1.selectedDestination == .smart(.calendar))
        #expect(win2.selectedDestination == .area("工作"))

        // Calendar drag-drop reschedule preserves hour/minute for timed tasks
        let dec30 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30))!
        let dropped = await win1.handleDrop(.tasks(["c1"]), ontoCalendarDay: dec30, calendar: calendar)
        #expect(dropped)
        #expect(win1.reminders(onDay: dec30, calendar: calendar).map(\.id) == ["c1"])
        let newDue = win1.reminder(for: "c1")?.dueDate
        #expect(newDue.map { calendar.component(.hour, from: $0) } == 15)
        #expect(newDue.map { calendar.component(.minute, from: $0) } == 30)

        // Wait for debounced observer refresh on sibling Window 2
        try? await Task.sleep(for: .milliseconds(350))
        #expect(win2.reminders(onDay: dec30, calendar: calendar).map(\.id) == ["c1"])
    }
}

@MainActor @Test func allSmartListIncludesOverdueAndOpenTasksOnly() async {
    let now = Date()
    let cal = Calendar.current
    let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
    let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
    var someday = ReminderItem(id: "someday", listID: "work", title: "某天")
    someday.setSomeday(true)
    let store = MockRemindersStore()
    store.lists = [ReminderList(id: "inbox", title: "提醒事项", isDefault: true),
                   ReminderList(id: "work", title: "工作")]
    store.reminders = [
        ReminderItem(id: "overdue", listID: "work", title: "已过期", dueDate: yesterday),
        ReminderItem(id: "today", listID: "work", title: "今天", dueDate: now),
        ReminderItem(id: "future", listID: "inbox", title: "未来", dueDate: tomorrow),
        ReminderItem(id: "anytime", listID: "inbox", title: "随时"),
        ReminderItem(id: "completed", listID: "work", title: "完成", isCompleted: true),
        someday
    ]
    let state = AppState(store: store)
    await state.bootstrap()
    #expect(state.sidebarBadgeCount(for: .all) == 4)
    #expect(Set(state.allReminders().map(\.id)) == ["overdue", "today", "future", "anytime"])
    state.selectedDestination = .smart(.all)
    #expect(Set(state.visibleOrderedItemIDs()) == ["overdue", "today", "future", "anytime"])
}
