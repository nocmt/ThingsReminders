import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
@Suite("Logbook Pagination, Archive & Things 3 Import Tests")
struct LogbookArchiveImportTests {
    private let calendar: Calendar
    private let now: Date

    init() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        self.calendar = cal
        self.now = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15, minute: 0))!
    }

    // MARK: - Logbook Pagination & Derived Caches

    @Test func logbookPaginationSlicesAndResetsAndFiltersBeforeSlicing() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        var items: [ReminderItem] = []
        for idx in 0..<130 {
            let completion = calendar.date(byAdding: .hour, value: -idx * 3, to: now)!
            let tags = idx == 94 ? ["深层标签"] : (idx % 2 == 0 ? ["常规"] : [])
            items.append(
                ReminderItem(
                    id: "done-\(idx)",
                    listID: "work",
                    title: "完成项 \(idx)",
                    tags: tags,
                    isCompleted: true,
                    completionDate: completion
                )
            )
        }
        store.reminders = items

        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.logbook)

        #expect(state.totalCompletedCount == 130)
        let page1 = state.logbookPage(now: now, calendar: calendar)
        #expect(page1.displayedCount == 50)
        #expect(page1.totalCount == 130)
        #expect(page1.remainingCount == 80)
        #expect(page1.hasMore)
        #expect(page1.sections.flatMap(\.items).first?.id == "done-0")
        #expect(state.visibleOrderedItemIDs(now: now, calendar: calendar).count == 50)

        state.loadMoreLogbookItems()
        let page2 = state.logbookPage(now: now, calendar: calendar)
        #expect(page2.displayedCount == 100)
        #expect(page2.remainingCount == 30)
        #expect(page2.hasMore)
        #expect(state.visibleOrderedItemIDs(now: now, calendar: calendar).count == 100)

        state.loadMoreLogbookItems()
        let page3 = state.logbookPage(now: now, calendar: calendar)
        #expect(page3.displayedCount == 130)
        #expect(page3.remainingCount == 0)
        #expect(!page3.hasMore)

        // Changing tag filter resets limit AND filters BEFORE slicing
        state.selectedTagFilter = "深层标签"
        #expect(state.logbookDisplayLimit == state.logbookPageSize)
        let filtered = state.logbookPage(now: now, calendar: calendar)
        #expect(filtered.displayedCount == 1)
        #expect(filtered.totalCount == 1)
        #expect(filtered.sections.flatMap(\.items).map(\.id) == ["done-94"])

        #expect(state.availableTagsForCurrentView(now: now, calendar: calendar).contains("深层标签"))

        state.selectedTagFilter = nil
        state.loadMoreLogbookItems()
        #expect(state.logbookDisplayLimit == 100)
        state.selectedDestination = .smart(.today)
        #expect(state.logbookDisplayLimit == state.logbookPageSize)
    }

    @Test func derivedCachesInvalidateOnRemindersAndListsMutation() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [
            ReminderItem(id: "r1", listID: "work", title: "任务1", tags: ["旧标签"]),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        #expect(state.list(for: "work")?.title == "工作")
        #expect(state.allKnownTags == ["旧标签"])
        #expect(state.listProgress(for: "work") == (0, 1))

        state.reminders.append(ReminderItem(id: "r2", listID: "work", title: "任务2", tags: ["新标签"], isCompleted: true))
        state.lists.append(ReminderList(id: "life", title: "生活"))

        #expect(state.list(for: "life")?.title == "生活")
        #expect(state.allKnownTags == ["旧标签", "新标签"])
        #expect(state.listProgress(for: "work") == (1, 2))
    }

    // MARK: - Reminders-Native Archive Title Parsing

    @Test func reminderListArchiveTitleParsingAndRoundTrip() {
        let archivedArea = ReminderList(id: "a1", title: "已归档/工作")
        #expect(archivedArea.isArchived)
        #expect(!archivedArea.isProjectList)
        #expect(archivedArea.areaName == "工作")
        #expect(archivedArea.displayTitle == "工作")

        let archivedProj = ReminderList(id: "p1", title: "已归档/工作/项目1")
        #expect(archivedProj.isArchived)
        #expect(archivedProj.isProjectList)
        #expect(archivedProj.areaName == "工作")
        #expect(archivedProj.displayTitle == "项目1")

        let archivedNested = ReminderList(id: "p2", title: "已归档/工作/Q4/发布")
        #expect(archivedNested.isArchived)
        #expect(archivedNested.isProjectList)
        #expect(archivedNested.areaName == "工作")
        #expect(archivedNested.displayTitle == "Q4/发布")

        let englishArchive = ReminderList(id: "p3", title: "Archive/Work/Beta")
        #expect(englishArchive.isArchived)
        #expect(englishArchive.isProjectList)
        #expect(englishArchive.areaName == "Work")
        #expect(englishArchive.displayTitle == "Beta")

        // Idempotency and unarchive round-trip
        #expect(ReminderList.archivedTitle(for: "工作/项目1") == "已归档/工作/项目1")
        #expect(ReminderList.archivedTitle(for: "已归档/工作/项目1") == "已归档/工作/项目1")
        #expect(ReminderList.unarchivedTitle(for: "已归档/工作/项目1") == "工作/项目1")
        #expect(ReminderList.unarchivedTitle(for: "已归档/工作") == "工作")
        #expect(ReminderList.formattedProjectListTitle(area: "工作", project: "项目1", archived: true) == "已归档/工作/项目1")
    }

    // MARK: - Area & Project Archive / Unarchive (100% Apple Reminders Backed)

    @Test func archiveProjectAndAreaStoreInRemindersAndSyncAcrossFreshInstances() async throws {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
            ReminderList(id: "p1", title: "工作/上线", colorHex: "#509CFF"),
            ReminderList(id: "p2", title: "工作/维护", colorHex: "#509CFF"),
            ReminderList(id: "life", title: "生活", colorHex: "#FF9F0A"),
        ]
        store.reminders = [
            ReminderItem(id: "t1", listID: "p1", title: "上线检查", dueDate: calendar.startOfDay(for: now)),
            ReminderItem(id: "t2", listID: "p1", title: "已完成归档任务", isCompleted: true, completionDate: now),
            ReminderItem(id: "t3", listID: "p2", title: "修Bug", dueDate: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!),
            ReminderItem(id: "t4", listID: "work", title: "周会", tags: ["someday"]),
            ReminderItem(id: "t5", listID: "life", title: "买菜", dueDate: calendar.startOfDay(for: now)),
        ]

        let state = AppState(store: store)
        await state.bootstrap()

        // Archive a single project -> relocated to the very bottom of Reminders store with reminders preserved
        state.selectedDestination = .project("p1")
        await state.archiveProject(listID: "p1")

        #expect(store.lists.last?.title == "已归档/工作/上线")
        let p1ArchivedID = try #require(store.lists.first(where: { $0.title == "已归档/工作/上线" })?.id)
        #expect(store.reminders.first(where: { $0.id == "t1" })?.listID == p1ArchivedID)
        #expect(store.reminders.first(where: { $0.id == "t2" })?.listID == p1ArchivedID)
        #expect(state.selectedDestination == .area("工作"))
        #expect(state.isProjectArchived(state.projectList(for: p1ArchivedID)!))
        #expect(state.allProjectLists.map(\.id) == ["p2"])
        #expect(state.archivedStandaloneProjects.map(\.id) == [p1ArchivedID])
        #expect(state.activeCategorizedLists.map(\.id).contains(p1ArchivedID) == false)
        #expect(state.todayDaytimeReminders(now: now, calendar: calendar).map(\.id) == ["t5"])
        #expect(state.anytimeSections(now: now, calendar: calendar).flatMap(\.items).contains { $0.id == "t1" } == false)
        // Completed item from archived project stays in Logbook
        #expect(state.logbookPage(now: now, calendar: calendar).sections.flatMap(\.items).map(\.id) == ["t2"])

        // Undo toast restores archived project in Reminders store
        await state.undoToastAction()
        #expect(store.lists.first(where: { $0.id == p1ArchivedID })?.title == "工作/上线")
        #expect(!state.isProjectArchived(state.projectList(for: p1ArchivedID)!))
        #expect(Set(state.allProjectLists.map(\.displayTitle)) == ["上线", "维护"])

        // Pre-archive "上线", then archive the whole parent area "工作"
        await state.archiveProject(listID: p1ArchivedID)
        let p1PreArchivedID = try #require(store.lists.first(where: { $0.title == "已归档/工作/上线" })?.id)
        state.selectedDestination = .area("工作")
        await state.archiveArea(named: "工作")

        let workArchivedID = try #require(store.lists.first(where: { $0.title == "已归档/工作" })?.id)
        let p2ArchivedID = try #require(store.lists.first(where: { $0.title == "已归档/工作/维护" })?.id)
        // Archived lists sit at the bottom of store.lists (after active "生活")
        let lifeIndex = try #require(store.lists.firstIndex(where: { $0.title == "生活" }))
        #expect(store.lists.firstIndex(where: { $0.id == workArchivedID })! > lifeIndex)
        #expect(store.lists.firstIndex(where: { $0.id == p1PreArchivedID })! > lifeIndex)
        #expect(store.lists.firstIndex(where: { $0.id == p2ArchivedID })! > lifeIndex)
        #expect(state.selectedDestination == .smart(.today))
        #expect(state.areaGroups.map(\.name) == ["生活"])
        #expect(state.archivedAreaGroups.map(\.name) == ["工作"])
        #expect(state.archivedStandaloneProjects.isEmpty)
        #expect(state.todayDaytimeReminders(now: now, calendar: calendar).map(\.id) == ["t5"])
        #expect(state.upcomingSections(now: now, calendar: calendar).isEmpty)
        #expect(state.somedayReminders().isEmpty)

        // Undo archiveArea ONLY restores the lists that archiveArea itself archived ("工作" & "维护"), leaving pre-archived "上线" archived!
        await state.undoToastAction()
        #expect(store.lists.first(where: { $0.id == workArchivedID })?.title == "工作")
        #expect(store.lists.first(where: { $0.id == p2ArchivedID })?.title == "工作/维护")
        #expect(store.lists.first(where: { $0.id == p1PreArchivedID })?.title == "已归档/工作/上线")

        // Archive "工作" again and verify a BRAND-NEW AppState + SharedAppBridge sees identical archived state strictly from Reminders store
        await state.archiveArea(named: "工作")
        let finalWorkID = try #require(store.lists.first(where: { $0.title == "已归档/工作" })?.id)
        let finalP1ID = try #require(store.lists.first(where: { $0.title == "已归档/工作/上线" })?.id)
        let finalP2ID = try #require(store.lists.first(where: { $0.title == "已归档/工作/维护" })?.id)
        let freshState = AppState(store: store, bridge: SharedAppBridge())
        await freshState.bootstrap()
        #expect(freshState.archivedAreaGroups.map(\.name) == ["工作"])
        #expect(freshState.isProjectDirectlyArchived(finalP1ID))
        #expect(freshState.isProjectDirectlyArchived(finalP2ID))

        // QuickFind surfaces archived items on non-empty search
        let matches = freshState.quickFindResults(query: "上线")
        #expect(matches.contains {
            if case .destination(.project(let pid), _, let subtitle, _, _) = $0 {
                return pid == finalP1ID && subtitle.contains("已归档")
            }
            return false
        })

        // Rename archived area preserves "已归档/" prefix on all lists
        await freshState.renameArea(from: "工作", to: "事业", colorHex: "#34A853")
        #expect(store.lists.first(where: { $0.id == finalWorkID })?.title == "已归档/事业")
        #expect(store.lists.first(where: { $0.id == finalP1ID })?.title == "已归档/事业/上线")
        #expect(freshState.isAreaArchived("事业"))
        #expect(!freshState.isAreaArchived("工作"))

        // Unarchiving a project inside an archived area also restores parent direct list
        await freshState.unarchiveProject(listID: finalP1ID)
        #expect(store.lists.first(where: { $0.id == finalWorkID })?.title == "事业")
        #expect(store.lists.first(where: { $0.id == finalP1ID })?.title == "事业/上线")
        #expect(!freshState.isAreaArchived("事业"))
        #expect(!freshState.isProjectDirectlyArchived(finalP1ID))
        #expect(freshState.areaGroups.map(\.name).contains("事业"))
    }

    @Test func somedayProjectHidesFromAreaShowsInSomedayAndRoundTrips() async throws {
        // Parsing & round-trip checks
        let parsedZh = ReminderList(id: "s1", title: "某天/工作/项目1")
        #expect(parsedZh.isSomeday)
        #expect(!parsedZh.isArchived)
        #expect(parsedZh.isProjectList)
        #expect(parsedZh.areaName == "工作")
        #expect(parsedZh.displayTitle == "项目1")

        let parsedEn = ReminderList(id: "s2", title: "Someday/Work/Beta")
        #expect(parsedEn.isSomeday)
        #expect(parsedEn.areaName == "Work")
        #expect(parsedEn.displayTitle == "Beta")

        #expect(ReminderList.somedayTitle(for: "工作/项目1") == "某天/工作/项目1")
        #expect(ReminderList.somedayTitle(for: "某天/工作/项目1") == "某天/工作/项目1")
        #expect(ReminderList.activeTitle(for: "某天/工作/项目1") == "工作/项目1")

        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "p1", title: "工作/长期规划"),
            ReminderList(id: "p2", title: "工作/常规项目"),
        ]
        store.reminders = [
            ReminderItem(id: "r1", listID: "p1", title: "调研方案", dueDate: calendar.startOfDay(for: now)),
            ReminderItem(id: "r2", listID: "p2", title: "日常任务", dueDate: calendar.startOfDay(for: now)),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        state.selectedDestination = .project("p1")
        await state.setProjectSomeday(listID: "p1", isSomeday: true)

        #expect(store.lists.first(where: { $0.id == "p1" })?.title == "某天/工作/长期规划")
        #expect(state.selectedDestination == .smart(.someday))
        #expect(state.areaGroup(named: "工作")?.projectLists.filter { !$0.isSomeday }.map(\.id) == ["p2"])
        #expect(state.areaGroups.first(where: { $0.name == "工作" })?.projectLists.map(\.id) == ["p2"])
        #expect(state.allProjectLists.map(\.id) == ["p2"])
        #expect(state.somedayProjectLists.map(\.id) == ["p1"])
        #expect(state.todayDaytimeReminders(now: now, calendar: calendar).map(\.id) == ["r2"])
        #expect(state.anytimeSections(now: now, calendar: calendar).flatMap(\.items).map(\.id) == ["r2"])
        #expect(state.sidebarBadgeCount(for: .someday, now: now, calendar: calendar) == 1)

        // Fresh AppState sees identical Someday state from Reminders store
        let fresh = AppState(store: store, bridge: SharedAppBridge())
        await fresh.bootstrap()
        #expect(fresh.somedayProjectLists.map(\.id) == ["p1"])
        #expect(fresh.areaGroups.first(where: { $0.name == "工作" })?.projectLists.map(\.id) == ["p2"])

        // Dragging Someday project onto Anytime restores it under "工作"
        let movedBack = await fresh.handleDrop(.project("p1"), ontoSmartList: .anytime)
        #expect(movedBack)
        #expect(store.lists.first(where: { $0.id == "p1" })?.title == "工作/长期规划")
        #expect(fresh.somedayProjectLists.isEmpty)
        #expect(Set(fresh.allProjectLists.map(\.id)) == ["p1", "p2"])

        // Dragging active project onto Someday moves it back to Someday
        let movedToSomeday = await fresh.handleDrop(.project("p1"), ontoSmartList: .someday)
        #expect(movedToSomeday)
        #expect(fresh.somedayProjectLists.map(\.id) == ["p1"])
        // Undo restores it immediately
        await fresh.undoToastAction()
        #expect(fresh.somedayProjectLists.isEmpty)
    }

    @Test func relocateAllArchivedListsToBottomMovesLegacyArchivedListsToEnd() async throws {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "old-arch", title: "已归档/旧分区"),
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "life", title: "生活"),
        ]
        store.reminders = [
            ReminderItem(id: "r-old", listID: "old-arch", title: "保留的历史任务", isCompleted: true, completionDate: now),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.relocateAllArchivedListsToBottom()
        #expect(store.lists.last?.title == "已归档/旧分区")
        let relocatedID = try #require(store.lists.last?.id)
        #expect(relocatedID != "old-arch")
        #expect(store.reminders.first(where: { $0.id == "r-old" })?.listID == relocatedID)
    }

    @Test func archiveRejectsReadOnlyList() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "ro", title: "工作/只读", allowsContentModifications: false),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.archiveProject(listID: "ro")
        #expect(state.errorMessage == RemindersStoreError.listNotModifiable.localizedDescription)
        #expect(store.lists.first(where: { $0.id == "ro" })?.title == "工作/只读")
    }

    // MARK: - Things 3 Importer

    @Test func things3ImporterMapsStructureDatesTagsAndDeduplicates() async throws {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
        ]

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let deadline = calendar.date(byAdding: .day, value: 5, to: calendar.startOfDay(for: now))!
        let completedDate = calendar.date(byAdding: .day, value: -1, to: now)!

        let snapshot = Things3Snapshot(
            areas: [
                Things3Area(id: "a1", name: "工作"),
            ],
            projects: [
                Things3Project(id: "p1", name: "发布", areaID: "a1", areaName: "工作"),
                Things3Project(id: "p2", name: "个人网站"),
                Things3Project(id: "p3", name: "旧项目", status: .completed, areaID: "a1", areaName: "工作"),
            ],
            todos: [
                Things3Todo(id: "t-inbox", name: "买耳机", isInInbox: true),
                Things3Todo(
                    id: "t-today",
                    name: "写发布说明",
                    notes: "先列要点\n- [ ] 检查版本号\n- [x] 更新截图",
                    areaID: "a1",
                    areaName: "工作",
                    projectID: "p1",
                    projectName: "发布",
                    tagNames: ["重点", "文档"],
                    dueDate: deadline,
                    activationDate: now,
                    isInToday: true
                ),
                Things3Todo(
                    id: "t-upcoming",
                    name: "客户演示",
                    projectID: "p2",
                    projectName: "个人网站",
                    activationDate: tomorrow,
                    isInUpcoming: true
                ),
                Things3Todo(
                    id: "t-someday",
                    name: "学习 Rust",
                    areaID: "a1",
                    areaName: "工作",
                    isInSomeday: true
                ),
                Things3Todo(
                    id: "t-anytime",
                    name: "整理相册",
                    isInAnytime: true
                ),
                Things3Todo(
                    id: "t-done",
                    name: "旧已完成任务",
                    status: .completed,
                    areaID: "a1",
                    areaName: "工作",
                    projectID: "p3",
                    projectName: "旧项目",
                    completionDate: completedDate
                ),
                Things3Todo(
                    id: "t-cancel",
                    name: "已取消需求",
                    status: .canceled,
                    areaID: "a1",
                    areaName: "工作",
                    completionDate: completedDate
                ),
            ]
        )

        // First import: open tasks only (skips completed project p3)
        let report1 = try await Things3Importer.importSnapshot(
            snapshot,
            into: store,
            options: Things3ImportOptions(includeCompleted: false, skipDuplicates: true),
            now: now,
            calendar: calendar
        )
        #expect(report1.createdLists == 3) // 工作, 工作/发布, 独立项目/个人网站
        #expect(report1.createdTasks == 5)
        #expect(report1.skippedDuplicates == 0)
        #expect(report1.failedTasks == 0)

        let state = AppState(store: store)
        await state.bootstrap()

        #expect(Set(state.areaGroups.map(\.name)) == ["工作", "独立项目"])
        #expect(state.areaGroup(named: "工作")?.projectLists.map(\.displayTitle) == ["发布"])
        #expect(state.areaGroup(named: "独立项目")?.projectLists.map(\.displayTitle) == ["个人网站"])

        #expect(state.inboxReminders(now: now, calendar: calendar).map(\.title) == ["买耳机"])
        #expect(state.todayDaytimeReminders(now: now, calendar: calendar).map(\.title) == ["写发布说明"])
        #expect(state.upcomingSections(now: now, calendar: calendar).flatMap(\.items).map(\.title) == ["客户演示"])
        #expect(state.somedayReminders().map(\.title) == ["学习 Rust"])
        let unfiled = state.anytimeSections(now: now, calendar: calendar).first { $0.id == "anytime:unfiled" }
        #expect(Set(unfiled?.items.map(\.title) ?? []) == ["买耳机", "整理相册"])

        let todayTask = try #require(state.todayDaytimeReminders(now: now, calendar: calendar).first)
        #expect(todayTask.deadlineDate != nil)
        #expect(calendar.isDate(todayTask.deadlineDate!, inSameDayAs: deadline))
        #expect(Set(todayTask.tags) == ["重点", "文档"])
        #expect(todayTask.checklist.count == 2)
        #expect(todayTask.notesBody == "先列要点")

        // Second import with skipDuplicates: 0 new tasks
        let report2 = try await Things3Importer.importSnapshot(
            snapshot,
            into: store,
            options: Things3ImportOptions(includeCompleted: false, skipDuplicates: true),
            now: now,
            calendar: calendar
        )
        #expect(report2.createdLists == 0)
        #expect(report2.createdTasks == 0)
        #expect(report2.skippedDuplicates == 5)

        // Third import with includeCompleted = true creates completed project as "已归档/工作/旧项目"
        let report3 = try await Things3Importer.importSnapshot(
            snapshot,
            into: store,
            options: Things3ImportOptions(includeCompleted: true, skipDuplicates: true),
            now: now,
            calendar: calendar
        )
        #expect(report3.createdLists == 1)
        #expect(report3.createdTasks == 2)
        #expect(report3.skippedDuplicates == 5)
        #expect(store.lists.contains(where: { $0.title == "已归档/工作/旧项目" }))

        let canceled = try #require(store.reminders.first { $0.title == "已取消需求" })
        #expect(canceled.isCompleted)
        #expect(canceled.isCanceled)
    }

    @Test func things3SnapshotJSONDecodingHandlesFractionalAndStandardISO8601() throws {
        let json = """
        {
          "areas": [{"id": "a1", "name": "工作"}],
          "projects": [],
          "todos": [
            {
              "id": "t1",
              "name": "测试任务",
              "notes": "",
              "status": "open",
              "areaID": "a1",
              "areaName": "工作",
              "projectID": null,
              "projectName": null,
              "tagNames": ["标签1"],
              "dueDate": "2026-12-31T00:00:00.000Z",
              "activationDate": "2026-12-29T00:00:00Z",
              "completionDate": null,
              "isInInbox": false,
              "isInToday": true,
              "isInUpcoming": false,
              "isInAnytime": false,
              "isInSomeday": false
            }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try Things3AppleScriptSource.decodeSnapshot(from: json)
        #expect(decoded.areas.count == 1)
        #expect(decoded.todos.count == 1)
        #expect(decoded.todos[0].dueDate != nil)
        #expect(decoded.todos[0].activationDate != nil)
        #expect(decoded.todos[0].isInToday)
    }

    // MARK: - Multi-Window Requests & Instant In-Memory Seeding

    @Test func windowOpenRequestGeneratesUniqueIDsAndRoundTripsCodable() throws {
        let req1 = WindowOpenRequest(destination: .smart(.today))
        let req2 = WindowOpenRequest(destination: .smart(.today))
        #expect(req1 != req2)
        #expect(req1.windowID != req2.windowID)
        #expect(req1.destination == req2.destination)

        let data = try JSONEncoder().encode(req1)
        let decoded = try JSONDecoder().decode(WindowOpenRequest.self, from: data)
        #expect(decoded == req1)
    }

    @Test func newWindowSeedsImmediatelyFromInMemoryBridgeSnapshot() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "p1", title: "工作/新窗口项目"),
        ]
        store.reminders = [
            ReminderItem(id: "r1", listID: "p1", title: "首帧可见任务"),
        ]
        let sharedBridge = SharedAppBridge()
        let win1 = AppState(store: store, initialDestination: .smart(.today), bridge: sharedBridge)
        await win1.bootstrap()

        // Construct Window 2 BEFORE calling win2.bootstrap(): should already have snapshot data from in-memory bridge.
        let win2 = AppState(store: store, initialDestination: .project("p1"), bridge: sharedBridge)
        #expect(win2.lists.count == 2)
        #expect(win2.reminders.count == 1)
        #expect(win2.currentTitle == "新窗口项目")
        #expect(win2.projectTasks(for: "p1").map(\.title) == ["首帧可见任务"])
    }

    // MARK: - System Calendar Events

    @Test func calendarEventSpansAllDayMultiDayOvernightAndMidnightBoundary() {
        let day1 = calendar.startOfDay(for: now)
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        let day3 = calendar.date(byAdding: .day, value: 2, to: day1)!
        let day4 = calendar.date(byAdding: .day, value: 3, to: day1)!

        let allDayOne = CalendarEventItem(
            eventIdentifier: "e-all-1",
            calendarID: "c1",
            calendarTitle: "个人",
            title: "休假",
            startDate: day1,
            endDate: calendar.date(bySettingHour: 23, minute: 59, second: 59, of: day1)!,
            isAllDay: true
        )
        #expect(allDayOne.spans(day: day1, calendar: calendar))
        #expect(!allDayOne.spans(day: day2, calendar: calendar))
        #expect(allDayOne.timeLabel(on: day1, calendar: calendar) == "全天")

        let allDayMulti = CalendarEventItem(
            eventIdentifier: "e-all-3",
            calendarID: "c1",
            calendarTitle: "个人",
            title: "出差",
            startDate: day1,
            endDate: day3,
            isAllDay: true
        )
        #expect(allDayMulti.spans(day: day1, calendar: calendar))
        #expect(allDayMulti.spans(day: day2, calendar: calendar))
        #expect(allDayMulti.spans(day: day3, calendar: calendar))
        #expect(!allDayMulti.spans(day: day4, calendar: calendar))

        // 22:00–00:00 must NOT bleed into day2
        let midnightEnd = CalendarEventItem(
            eventIdentifier: "e-midnight",
            calendarID: "c1",
            calendarTitle: "工作",
            title: "晚间发布",
            startDate: calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day1)!,
            endDate: day2
        )
        #expect(midnightEnd.spans(day: day1, calendar: calendar))
        #expect(!midnightEnd.spans(day: day2, calendar: calendar))
        #expect(midnightEnd.timeLabel(on: day1, calendar: calendar) == "22:00 – 00:00")

        // 23:00–01:00 overnight spans both day1 and day2
        let overnight = CalendarEventItem(
            eventIdentifier: "e-overnight",
            calendarID: "c1",
            calendarTitle: "工作",
            title: "跨夜维护",
            startDate: calendar.date(bySettingHour: 23, minute: 0, second: 0, of: day1)!,
            endDate: calendar.date(bySettingHour: 1, minute: 0, second: 0, of: day2)!
        )
        #expect(overnight.spans(day: day1, calendar: calendar))
        #expect(overnight.spans(day: day2, calendar: calendar))
        #expect(overnight.timeLabel(on: day1, calendar: calendar) == "23:00 起")
        #expect(overnight.timeLabel(on: day2, calendar: calendar) == "截至 01:00")

        // Zero-duration event
        let instant = CalendarEventItem(
            eventIdentifier: "e-zero",
            calendarID: "c1",
            calendarTitle: "工作",
            title: "签到",
            startDate: calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day1)!,
            endDate: calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day1)!
        )
        #expect(instant.spans(day: day1, calendar: calendar))
        #expect(!instant.spans(day: day2, calendar: calendar))
        #expect(instant.timeLabel(on: day1, calendar: calendar) == "09:30")
    }

    @Test func appStateLoadsFiltersAndGroupsSystemCalendarEventsAcrossWindows() async {
        let store = MockRemindersStore()
        store.calendarAuth = .fullAccess
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let day1 = calendar.startOfDay(for: Date())
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        store.reminders = [
            ReminderItem(id: "u1", listID: "inbox", title: "明日任务", dueDate: day2),
        ]
        store.systemCalendars = [
            SystemCalendarInfo(id: "cal-work", title: "工作", sourceTitle: "iCloud", colorHex: "#2D8CFF"),
            SystemCalendarInfo(id: "cal-life", title: "个人", sourceTitle: "iCloud", colorHex: "#34A853"),
        ]
        store.calendarEvents = [
            CalendarEventItem(
                eventIdentifier: "ev-timed-2",
                calendarID: "cal-work",
                calendarTitle: "工作",
                calendarColorHex: "#2D8CFF",
                title: "项目评审",
                startDate: calendar.date(bySettingHour: 15, minute: 0, second: 0, of: day1)!,
                endDate: calendar.date(bySettingHour: 16, minute: 0, second: 0, of: day1)!
            ),
            CalendarEventItem(
                eventIdentifier: "ev-allday",
                calendarID: "cal-life",
                calendarTitle: "个人",
                calendarColorHex: "#34A853",
                title: "生日",
                startDate: day1,
                endDate: day2,
                isAllDay: true
            ),
            CalendarEventItem(
                eventIdentifier: "ev-timed-1",
                calendarID: "cal-work",
                calendarTitle: "工作",
                calendarColorHex: "#2D8CFF",
                title: "晨会",
                startDate: calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day1)!,
                endDate: calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day1)!
            ),
        ]

        let bridge = SharedAppBridge()
        let win1 = AppState(store: store, bridge: bridge)
        await win1.bootstrap()

        #expect(win1.calendarAuthState == .fullAccess)
        #expect(win1.systemCalendars.count == 2)
        // Sorted: all-day first, then 09:30, then 15:00
        #expect(win1.visibleCalendarEvents(onDay: day1, calendar: calendar).map(\.title) == ["生日", "晨会", "项目评审"])

        // Multi-day grouping places all-day event on both day1 and day2
        let grouped = win1.calendarEventsGroupedByDay(forDays: [day1, day2], calendar: calendar)
        #expect(grouped[day1]?.count == 3)
        #expect(grouped[day2]?.map(\.title) == ["生日"])

        // Toggle visibility syncs across second window via shared in-memory bridge
        let win2 = AppState(store: store, bridge: bridge)
        win1.toggleSystemCalendarVisibility("cal-work")
        #expect(win2.visibleCalendarEvents(onDay: day1, calendar: calendar).map(\.title) == ["生日"])

        win2.showAllSystemCalendars()
        #expect(win1.visibleCalendarEvents(onDay: day1, calendar: calendar).count == 3)

        // upcomingSections sets section.date on daily sections
        let upcoming = win1.upcomingSections(now: day1, calendar: calendar)
        #expect(upcoming.first?.date != nil)
        #expect(calendar.isDate(upcoming.first!.date!, inSameDayAs: day2))
    }

    // MARK: - Reordering & Scale / Cache Consistency Tests

    @Test func areaAndTaskReorderHandlesDownwardAdjacentAndEndMoves() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "a1", title: "Alpha"),
            ReminderList(id: "a2", title: "Beta"),
            ReminderList(id: "a3", title: "Gamma"),
            ReminderList(id: "a4", title: "Delta"),
        ]
        store.reminders = [
            ReminderItem(id: "t1", listID: "a1", title: "任务 1", creationDate: calendar.date(byAdding: .minute, value: -1, to: now)),
            ReminderItem(id: "t2", listID: "a1", title: "任务 2", creationDate: calendar.date(byAdding: .minute, value: -2, to: now)),
            ReminderItem(id: "t3", listID: "a1", title: "任务 3", creationDate: calendar.date(byAdding: .minute, value: -3, to: now)),
            ReminderItem(id: "t4", listID: "a1", title: "任务 4", creationDate: calendar.date(byAdding: .minute, value: -4, to: now)),
        ]

        let state = AppState(store: store)
        await state.bootstrap()

        // Areas initial alphabetical order
        #expect(state.areaGroups.map(\.name) == ["Alpha", "Beta", "Delta", "Gamma"])

        // Downward adjacent: index 0 -> index 1
        state.reorderArea(moving: "Alpha", to: "Beta")
        #expect(state.areaGroups.map(\.name) == ["Beta", "Alpha", "Delta", "Gamma"])

        // Upward: index 2 (Delta) -> index 0 (Beta)
        state.reorderArea(moving: "Delta", to: "Beta")
        #expect(state.areaGroups.map(\.name) == ["Delta", "Beta", "Alpha", "Gamma"])

        // Move to end via reorderArea(named:before: nil)
        state.reorderArea(named: "Delta", before: nil)
        #expect(state.areaGroups.map(\.name) == ["Beta", "Alpha", "Gamma", "Delta"])

        // Self-drop is a no-op
        state.reorderArea(moving: "Alpha", to: "Alpha")
        #expect(state.areaGroups.map(\.name) == ["Beta", "Alpha", "Gamma", "Delta"])

        // Move last to end is a no-op
        state.reorderArea(named: "Delta", before: nil)
        #expect(state.areaGroups.map(\.name) == ["Beta", "Alpha", "Gamma", "Delta"])

        // Case-insensitive downward adjacent & delegate via reorderArea(named:before:)
        state.reorderArea(named: "beta", before: "alpha")
        #expect(state.areaGroups.map(\.name) == ["Alpha", "Beta", "Gamma", "Delta"])

        // Tasks in Area bucket
        state.selectedDestination = .area("Alpha")
        let bucketKey = "area:alpha"
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t1", "t2", "t3", "t4"])

        // Downward adjacent: index 0 (t1) -> index 1 (t2)
        state.reorderTask(id: "t1", beforeID: "t2", inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t2", "t1", "t3", "t4"])

        // Upward: index 2 (t3) -> index 0 (t2)
        state.reorderTask(id: "t3", beforeID: "t2", inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t3", "t2", "t1", "t4"])

        // Move to end: beforeID nil
        state.reorderTask(id: "t3", beforeID: nil, inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t2", "t1", "t4", "t3"])

        // Stale beforeID is a no-op
        state.reorderTask(id: "t2", beforeID: "non-existent-id", inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t2", "t1", "t4", "t3"])

        // Self-drop is a no-op
        state.reorderTask(id: "t1", beforeID: "t1", inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t2", "t1", "t4", "t3"])

        // Moving last element to end is a no-op
        state.reorderTask(id: "t3", beforeID: nil, inBucket: bucketKey)
        #expect(state.areaDirectTasks(for: "Alpha").map(\.id) == ["t2", "t1", "t4", "t3"])
    }

    @Test func performanceCachesStayConsistentAcrossMutationsAndScale() async {
        let store = MockRemindersStore()
        var seededLists: [ReminderList] = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
        ]

        // 10 areas + 20 projects (2 per area), plus 1 archived area/project
        for a in 0..<10 {
            seededLists.append(ReminderList(id: "area-\(a)", title: "Area\(a)", colorHex: "#509CFF"))
            for p in 0..<2 {
                seededLists.append(ReminderList(id: "proj-\(a)-\(p)", title: "Area\(a)/Proj\(p)", colorHex: "#34A853"))
            }
        }
        seededLists.append(ReminderList(id: "arch-area", title: "已归档/OldArea", colorHex: "#6D7C90"))
        seededLists.append(ReminderList(id: "arch-proj", title: "已归档/OldArea/OldProj", colorHex: "#6D7C90"))
        store.lists = seededLists

        let startOfToday = calendar.startOfDay(for: now)
        let tagPool = ["Work", "urgent", "Review", "Personal", "DeepFocus"]
        var seededReminders: [ReminderItem] = []
        seededReminders.reserveCapacity(2150)

        // 2,000 completed reminders spread across lists and dates
        for i in 0..<2000 {
            let listID = (i % 5 == 0) ? "arch-proj" : "proj-\(i % 10)-\(i % 2)"
            let completion = calendar.date(byAdding: .hour, value: -(i + 1), to: now)!
            let tag = tagPool[i % tagPool.count]
            seededReminders.append(
                ReminderItem(
                    id: "done-\(i)",
                    listID: listID,
                    title: "已完成任务 \(i)",
                    tags: i % 3 == 0 ? [tag] : [],
                    dueDate: completion,
                    isCompleted: true,
                    completionDate: completion,
                    creationDate: completion
                )
            )
        }

        // 150 open reminders across inbox, today, upcoming, anytime, someday, areas, projects, archived
        for i in 0..<150 {
            let listID: String
            var dueDate: Date? = nil
            var tags: [String] = []
            switch i {
            case 0..<20:
                listID = "inbox"
            case 20..<40:
                listID = "inbox"
                tags = ["someday"]
            case 40..<70:
                listID = "proj-\(i % 10)-\(i % 2)"
                dueDate = calendar.date(byAdding: .hour, value: i % 6, to: startOfToday)
                tags = [i % 2 == 0 ? "Work" : "work", "urgent"]
            case 70..<100:
                listID = "area-\(i % 10)"
                dueDate = calendar.date(byAdding: .day, value: (i % 14) + 1, to: startOfToday)
                tags = ["Review"]
            case 100..<120:
                listID = "proj-\(i % 10)-\(i % 2)"
                tags = ["Personal"]
            case 120..<135:
                listID = "area-\(i % 10)"
                tags = ["DeepFocus"]
            default:
                listID = "arch-proj"
                dueDate = startOfToday
                tags = ["ArchivedTag"]
            }
            seededReminders.append(
                ReminderItem(
                    id: "open-\(i)",
                    listID: listID,
                    title: "待办任务 \(i)",
                    tags: tags,
                    dueDate: dueDate,
                    isCompleted: false,
                    creationDate: calendar.date(byAdding: .minute, value: -i, to: now)
                )
            )
        }
        store.reminders = seededReminders

        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.today)

        let gridDays = CalendarGridHelper.monthGridDays(for: now, calendar: calendar)
        #expect(gridDays.count >= 28)

        let startTime = CFAbsoluteTimeGetCurrent()
        let areas = state.areaGroups
        let inboxBadge = state.sidebarBadgeCount(for: .inbox, now: now, calendar: calendar)
        let todayBadge = state.sidebarBadgeCount(for: .today, now: now, calendar: calendar)
        let upcomingBadge = state.sidebarBadgeCount(for: .upcoming, now: now, calendar: calendar)
        let anytimeBadge = state.sidebarBadgeCount(for: .anytime, now: now, calendar: calendar)
        let somedayBadge = state.sidebarBadgeCount(for: .someday, now: now, calendar: calendar)
        let tagCounts = state.openTagCounts()
        let grouped = state.remindersGroupedByDay(forDays: gridDays, includeCompleted: true, calendar: calendar)
        let todayDaytime = state.todayDaytimeReminders(now: now, calendar: calendar)
        let upcoming = state.upcomingSections(now: now, calendar: calendar)
        let anytime = state.anytimeSections(now: now, calendar: calendar)
        let someday = state.somedayReminders()
        let logbook = state.logbookPage(limit: 50, now: now, calendar: calendar)
        let elapsed = CFAbsoluteTimeGetCurrent() - startTime
        print("Scale benchmark (2000 completed + 150 open, 10 areas/20 projects, 42-day grid): \(String(format: "%.4f", elapsed))s")
        #expect(elapsed < 1.0)

        // Verify expected baseline counts
        #expect(areas.count == 10)
        #expect(inboxBadge == 20)
        #expect(todayBadge == 30)
        #expect(upcomingBadge == 30)
        #expect(anytimeBadge == 85) // 30 today + 20 project + 15 area + 20 unfiled
        #expect(somedayBadge == 20)
        #expect(todayDaytime.count == 30)
        #expect(upcoming.flatMap(\.items).count == 30)
        #expect(anytime.flatMap(\.items).count == anytimeBadge)
        #expect(someday.count == 20)
        #expect(logbook.displayedCount == 50)
        #expect(logbook.totalCount == 2000)
        #expect(!grouped.isEmpty)
        // Case-insensitive tag counting: 30 open reminders tagged "Work" or "work" + "urgent"
        #expect(tagCounts["work"] == 30)
        #expect(state.openCount(forTag: "WORK") == 30)
        #expect(state.openCount(forTag: "Work") == 30)
        #expect(state.openCount(forTag: "urgent") == 30)
        #expect(tagCounts["review"] == 30)
        #expect(tagCounts["personal"] == 20)
        #expect(tagCounts["deepfocus"] == 15)

        // --- Mutate lists, reminders (add/complete/edit tags), and manualAreaOrder ---
        // 1. Add a new open reminder in inbox with mixed-case duplicate tag + new tag
        state.reminders.append(
            ReminderItem(
                id: "open-new",
                listID: "inbox",
                title: "新增收件箱任务",
                tags: ["wOrK", "BrandNew", "brandnew"],
                isCompleted: false,
                creationDate: now
            )
        )
        #expect(state.sidebarBadgeCount(for: .inbox, now: now, calendar: calendar) == 21)
        #expect(state.openTagCounts()["work"] == 31)
        #expect(state.openCount(forTag: "WORK") == 31)
        // Deduplicated per item
        #expect(state.openTagCounts()["brandnew"] == 1)
        #expect(state.openCount(forTag: "BrandNew") == 1)

        // 2. Complete an existing open reminder (open-40 is in today with Work + urgent)
        if let idx = state.reminders.firstIndex(where: { $0.id == "open-40" }) {
            state.reminders[idx].isCompleted = true
            state.reminders[idx].completionDate = now
        }
        #expect(state.sidebarBadgeCount(for: .today, now: now, calendar: calendar) == 29)
        #expect(state.todayDaytimeReminders(now: now, calendar: calendar).count == 29)
        #expect(state.openTagCounts()["work"] == 30)
        #expect(state.openCount(forTag: "urgent") == 29)
        #expect(state.logbookPage(limit: 50, now: now, calendar: calendar).totalCount == 2001)

        // 3. Edit tags on an open reminder
        if let idx = state.reminders.firstIndex(where: { $0.id == "open-new" }) {
            state.reminders[idx].tags = ["RenamedTag"]
        }
        #expect(state.openCount(forTag: "BrandNew") == 0)
        #expect(state.openCount(forTag: "work") == 29)
        #expect(state.openCount(forTag: "renamedtag") == 1)

        // 4. Add a new area list and verify cached areaGroups / list lookup update immediately
        state.lists.append(ReminderList(id: "area-extra", title: "ZExtraArea", colorHex: "#FF8C32"))
        #expect(state.areaGroups.count == 11)
        #expect(state.list(for: "area-extra")?.title == "ZExtraArea")
        #expect(state.areaGroup(named: "zextraarea")?.name == "ZExtraArea")

        // 5. Mutate manualAreaOrder directly and confirm cached areaGroups reflects it immediately
        state.bridge.manualAreaOrder = ["ZExtraArea", "Area9", "Area0"]
        #expect(state.areaGroups.prefix(3).map(\.name) == ["ZExtraArea", "Area9", "Area0"])
    }

    @Test func dockBadgeCountTracksTodayTasksAndLifecycle() async {
        #expect(AppState.dockBadgeLabel(for: 0) == nil)
        #expect(AppState.dockBadgeLabel(for: -1) == nil)
        #expect(AppState.dockBadgeLabel(for: 4) == "4")

        let todayStart = calendar.startOfDay(for: Date())
        let todayDaytime = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: todayStart)!
        let todayEvening = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: todayStart)!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: todayDaytime)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayDaytime)!

        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "area-work", title: "工作"),
            ReminderList(id: "arch-work", title: "已归档/工作"),
            ReminderList(id: "someday-proj", title: "某天/工作/以后再做"),
        ]
        store.reminders = [
            ReminderItem(id: "today-day", listID: "area-work", title: "今日白天", dueDate: todayDaytime),
            ReminderItem(id: "today-eve", listID: "area-work", title: "今日晚上", dueDate: todayEvening, hasDueTime: true),
            ReminderItem(id: "overdue", listID: "area-work", title: "逾期任务", dueDate: yesterday),
            ReminderItem(id: "completed-today", listID: "area-work", title: "已完成今日", dueDate: todayDaytime, isCompleted: true, completionDate: todayDaytime),
            ReminderItem(id: "tomorrow", listID: "area-work", title: "明日计划", dueDate: tomorrow),
            ReminderItem(id: "inbox-unscheduled", listID: "inbox", title: "收件箱未安排"),
            ReminderItem(id: "archived-today", listID: "arch-work", title: "已归档今日", dueDate: todayDaytime),
            ReminderItem(id: "someday-today", listID: "someday-proj", title: "某天今日", dueDate: todayDaytime),
        ]

        let bridge = SharedAppBridge()
        var recordedCounts: [Int] = []
        bridge.onTodayBadgeCountChanged = { count in
            recordedCounts.append(count)
        }

        let state = AppState(store: store, bridge: bridge)
        await state.bootstrap()

        #expect(bridge.todayBadgeCount == 3)
        #expect(state.dockBadgeLabel(now: todayStart, calendar: calendar) == "3")
        #expect(recordedCounts.contains(3))

        await state.toggleComplete(id: "today-day")
        #expect(bridge.todayBadgeCount == 2)
        #expect(state.dockBadgeLabel(now: todayStart, calendar: calendar) == "2")

        await state.deleteItem(id: "today-eve")
        #expect(bridge.todayBadgeCount == 1)
        #expect(state.dockBadgeLabel(now: todayStart, calendar: calendar) == "1")

        await state.toggleComplete(id: "overdue")
        #expect(bridge.todayBadgeCount == 0)
        #expect(state.dockBadgeLabel(now: todayStart, calendar: calendar) == nil)

        // Evaluated on tomorrow's date, the tomorrow upcoming task counts as 1
        let tomorrowCount = AppState.todayBadgeCount(
            lists: store.lists,
            reminders: state.reminders,
            now: tomorrow,
            calendar: calendar
        )
        #expect(tomorrowCount == 1)

        // Revoking authorization resets Dock badge count to 0
        state.reminders.append(
            ReminderItem(id: "re-added", listID: "area-work", title: "重新添加", dueDate: todayDaytime)
        )
        #expect(bridge.todayBadgeCount == 1)
        state.authState = .denied
        #expect(bridge.todayBadgeCount == 0)
        #expect(state.dockBadgeLabel(now: todayStart, calendar: calendar) == nil)
    }

    @Test func globalQuickEntryHotkeyConfigurationAndFloatingSessionSubmit() async {
        let bridge = SharedAppBridge()
        #expect(bridge.globalQuickEntryHotkey == .controlOptionSpace)
        #expect(bridge.globalQuickEntryHotkey.isEnabled == true)
        #expect(bridge.globalQuickEntryHotkey.key == .space)
        #expect(bridge.globalQuickEntryHotkey.modifiers == [.control, .option])
        #expect(bridge.globalQuickEntryHotkey.displayShortcut == "⌃⌥ Space")

        #expect(GlobalQuickEntryHotkey.disabled.isEnabled == false)
        #expect(GlobalQuickEntryHotkey.disabled.key == nil)

        struct HotkeyCombo: Hashable {
            let key: GlobalHotkeyKey
            let modifiers: GlobalHotkeyModifiers
        }
        var seenCombos: Set<HotkeyCombo> = []
        for preset in GlobalQuickEntryHotkey.allCases where preset.isEnabled {
            let key = preset.key!
            let inserted = seenCombos.insert(HotkeyCombo(key: key, modifiers: preset.modifiers)).inserted
            #expect(inserted)
        }

        var recordedChanges: [GlobalQuickEntryHotkey] = []
        bridge.onGlobalQuickEntryHotkeyChanged = { hotkey in
            recordedChanges.append(hotkey)
        }

        bridge.setGlobalQuickEntryHotkey(.optionSpace)
        bridge.setGlobalQuickEntryHotkey(.optionSpace)
        bridge.setGlobalQuickEntryHotkey(.disabled)
        #expect(recordedChanges == [.optionSpace, .disabled])

        let todayStart = calendar.startOfDay(for: Date())
        let todayDue = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: todayStart)!
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "area-work", title: "工作"),
        ]
        let mainState = AppState(store: store, bridge: bridge)
        await mainState.bootstrap()
        #expect(bridge.hasLoadedSnapshot == true)
        #expect(bridge.todayBadgeCount == 0)

        let floatingState = AppState(store: store, initialDestination: .smart(.inbox), bridge: bridge)
        #expect(floatingState.lists.count == 2)
        #expect(floatingState.areaGroups.map(\.name) == ["工作"])

        let draft = ReminderDraft(
            title: "全局快速录入测试任务",
            listID: floatingState.primaryInboxList?.id,
            dueDate: todayDue
        )
        await floatingState.createTaskFromQuickEntry(draft)

        #expect(store.reminders.contains { $0.title == "全局快速录入测试任务" })
        #expect(bridge.todayBadgeCount == 1)
    }

    @Test func projectReorderInsideAreaHandlesDownwardAdjacentUpwardEndAndSyncsAcrossWindows() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "p1", title: "工作/Alpha"),
            ReminderList(id: "p2", title: "工作/Beta"),
            ReminderList(id: "p3", title: "工作/Delta"),
            ReminderList(id: "p4", title: "工作/Gamma"),
            ReminderList(id: "l1", title: "生活/阅读"),
            ReminderList(id: "l2", title: "生活/运动"),
        ]

        let bridge = SharedAppBridge()
        let win1 = AppState(store: store, bridge: bridge)
        await win1.bootstrap()
        let win2 = AppState(store: store, bridge: bridge)

        // Initial alphabetical order
        #expect(win1.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p1", "p2", "p3", "p4"])
        #expect(win2.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p1", "p2", "p3", "p4"])

        // Downward adjacent: index 0 (p1) -> index 1 (p2)
        win1.reorderProject(moving: "p1", to: "p2", inArea: "工作")
        #expect(win1.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p2", "p1", "p3", "p4"])
        #expect(win2.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p2", "p1", "p3", "p4"])

        // Upward: index 2 (p3) -> index 0 (p2)
        win1.reorderProject(moving: "p3", to: "p2", inArea: "工作")
        #expect(win1.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p3", "p2", "p1", "p4"])

        // Move to end via beforeID: nil
        win1.reorderProject(id: "p3", beforeID: nil, inArea: "工作")
        #expect(win1.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p2", "p1", "p4", "p3"])

        // Self-drop and last-to-end are no-ops
        win1.reorderProject(moving: "p1", to: "p1", inArea: "工作")
        win1.reorderProject(id: "p3", beforeID: nil, inArea: "工作")
        #expect(win1.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p2", "p1", "p4", "p3"])

        // Other area unaffected
        #expect(win1.areaGroup(named: "生活")?.projectLists.map(\.id) == ["l1", "l2"])

        // Request merge sets pendingMergeRequest cleanly
        win1.requestMergeProject(sourceListID: "p2", into: "p1")
        #expect(win1.pendingMergeRequest?.sourceListID == "p2")
        #expect(win1.pendingMergeRequest?.targetListID == "p1")
        win1.cancelPendingMerge()
        #expect(win1.pendingMergeRequest == nil)

        // External deletion prunes stale project IDs while preserving remaining order
        store.lists.removeAll { $0.id == "p4" }
        await win1.refresh()
        await win2.refresh()
        #expect(bridge.manualProjectOrderByArea["工作"] == ["p2", "p1", "p3"])
        #expect(win2.areaGroup(named: "工作")?.projectLists.map(\.id) == ["p2", "p1", "p3"])
    }

    @Test func globalQuickEntryHotkeyPersistsInRemindersHidesFromAllViewsAndSyncsAcrossRestarts() async {
        // 1. Codec round-trip for every preset & preserves unknown future keys
        for preset in GlobalQuickEntryHotkey.allCases {
            let encoded = AppConfigCodec.encodeNotes(
                hotkey: preset,
                preserving: "header\n\(AppConfigCodec.marker)\nfuture_flag=enabled\n\(AppConfigCodec.hotkeyKey)=optionSpace"
            )
            #expect(AppConfigCodec.parseHotkey(from: encoded) == preset)
            #expect(encoded.contains("future_flag=enabled"))
        }

        // 2. Seed store with Inbox, Area, 1 Today open task, and 1 completed Logbook task
        let todayStart = calendar.startOfDay(for: Date())
        let todayDue = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: todayStart)!
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        store.reminders = [
            ReminderItem(id: "open-1", listID: "work", title: "今日待办", dueDate: todayDue),
            ReminderItem(id: "done-1", listID: "work", title: "已完成任务", isCompleted: true, completionDate: todayDue),
        ]

        // 3. Session 1: persist hotkey into Reminders
        let bridge1 = SharedAppBridge()
        let state1 = AppState(store: store, bridge: bridge1)
        await state1.bootstrap()
        #expect(bridge1.globalQuickEntryHotkey == .controlOptionSpace)

        bridge1.setGlobalQuickEntryHotkey(.optionSpace)
        await RemindersAppConfigStore.saveGlobalQuickEntryHotkey(.optionSpace, store: store, bridge: bridge1)

        let configsAfterFirstSave = store.reminders.filter { AppConfigCodec.isConfigReminder($0) }
        #expect(configsAfterFirstSave.count == 1)
        #expect(configsAfterFirstSave.first?.isCompleted == true)
        #expect(AppConfigCodec.parseHotkey(from: configsAfterFirstSave.first?.notesBody) == .optionSpace)

        // Config reminder must be invisible in AppState, Logbook, and Dock badge
        await state1.refresh()
        #expect(state1.reminders.count == 2)
        #expect(state1.reminders.contains { AppConfigCodec.isConfigReminder($0) } == false)
        #expect(state1.logbookPage(limit: 50, now: todayStart, calendar: calendar).totalCount == 1)
        #expect(bridge1.todayBadgeCount == 1)

        // Updating hotkey updates the SAME config reminder in-place (no duplicate!)
        bridge1.setGlobalQuickEntryHotkey(.commandShiftSpace)
        await RemindersAppConfigStore.saveGlobalQuickEntryHotkey(.commandShiftSpace, store: store, bridge: bridge1)
        let configsAfterSecondSave = store.reminders.filter { AppConfigCodec.isConfigReminder($0) }
        #expect(configsAfterSecondSave.count == 1)
        #expect(AppConfigCodec.parseHotkey(from: configsAfterSecondSave.first?.notesBody) == .commandShiftSpace)

        // 4. Simulate full app restart with brand new bridge & AppState
        let bridge2 = SharedAppBridge()
        #expect(bridge2.globalQuickEntryHotkey == .controlOptionSpace)
        var changedEvents: [GlobalQuickEntryHotkey] = []
        var persistEvents: [GlobalQuickEntryHotkey] = []
        bridge2.onGlobalQuickEntryHotkeyChanged = { changedEvents.append($0) }
        bridge2.onPersistGlobalQuickEntryHotkey = { persistEvents.append($0) }

        let state2 = AppState(store: store, bridge: bridge2)
        await state2.bootstrap()
        #expect(bridge2.globalQuickEntryHotkey == .commandShiftSpace)
        #expect(changedEvents == [.commandShiftSpace])
        #expect(persistEvents.isEmpty)
        #expect(state2.reminders.contains { AppConfigCodec.isConfigReminder($0) } == false)
        #expect(state2.logbookPage(limit: 50, now: todayStart, calendar: calendar).totalCount == 1)

        // 5. Simulate multi-Mac iCloud duplicate config reminders -> picks newest & hides both
        let olderDate = Date().addingTimeInterval(60)
        let newerDate = Date().addingTimeInterval(120)
        store.reminders.append(
            ReminderItem(
                id: "cfg-older",
                listID: "inbox",
                title: AppConfigCodec.defaultTitle,
                notesBody: AppConfigCodec.encodeNotes(hotkey: .optionSpace),
                isCompleted: true,
                completionDate: olderDate
            )
        )
        store.reminders.append(
            ReminderItem(
                id: "cfg-newer",
                listID: "inbox",
                title: AppConfigCodec.defaultTitle,
                notesBody: AppConfigCodec.encodeNotes(hotkey: .optionShiftSpace),
                isCompleted: true,
                completionDate: newerDate
            )
        )
        await state2.refresh()
        #expect(bridge2.globalQuickEntryHotkey == .optionShiftSpace)
        #expect(state2.reminders.count == 2)
        #expect(state2.reminders.contains { AppConfigCodec.isConfigReminder($0) } == false)
    }

    @Test func performanceCachesPreParsedListReminderLookupAndFastPathNotes() async {
        // 1. ReminderList pre-parsed fields stay accurate across title mutations.
        var list = ReminderList(id: "l1", title: "工作/项目A")
        #expect(list.isProjectList)
        #expect(list.hasArea)
        #expect(!list.isArchived)
        #expect(!list.isSomeday)
        #expect(list.areaName == "工作")
        #expect(list.displayTitle == "项目A")
        list.title = "已归档/项目/旧项目"
        #expect(list.isArchived)
        #expect(list.isStandaloneProject)
        #expect(!list.hasArea)
        #expect(list.displayTitle == "旧项目")
        list.title = "某天/生活/旅行"
        #expect(list.isSomeday)
        #expect(!list.isArchived)
        #expect(list.areaName == "生活")
        #expect(list.displayTitle == "旅行")

        // 2. NotesCodec fast path trims blank edge lines and keeps inner indentation.
        let plain = NotesCodec.parse("\n  \n  缩进第一行\n\n第二行\n  \n")
        #expect(plain.body == "  缩进第一行\n\n第二行")
        #expect(plain.checklist.isEmpty)
        #expect(plain.tags.isEmpty)
        #expect(plain.parentReminderID == nil)

        // 3. O(1) reminder(for:) cache + single-pass sidebar counts + silent refresh skipping.
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作"),
        ]
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        store.reminders = [
            ReminderItem(id: "r-in", listID: "inbox", title: "Inbox Item"),
            ReminderItem(id: "r-ov", listID: "work", title: "Overdue Item", dueDate: yesterday),
            ReminderItem(id: "r-td", listID: "work", title: "Today Item", dueDate: now),
            ReminderItem(id: "r-up", listID: "work", title: "Upcoming Item", dueDate: tomorrow),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        #expect(state.reminder(for: "r-in")?.title == "Inbox Item")
        #expect(state.sidebarBadgeCount(for: .inbox) == 1)
        #expect(state.overdueCountForToday() == 1)
        #expect(state.sidebarBadgeCount(for: .today) == 2)
        #expect(state.sidebarBadgeCount(for: .upcoming) == 1)
        #expect(state.sidebarBadgeCount(for: .anytime) == 3)

        // Custom non-today `now` bypasses today's snapshot accurately.
        let farFuture = Calendar.current.date(byAdding: .day, value: 30, to: now)!
        #expect(state.overdueCountForToday(now: farFuture) == 3)
        #expect(state.sidebarBadgeCount(for: .upcoming, now: farFuture) == 0)

        // Silent refresh with unchanged store preserves state and avoids flipping isLoading.
        await state.refresh(showLoading: false, includeCalendarIfFresh: false)
        #expect(state.reminder(for: "r-ov")?.title == "Overdue Item")
        #expect(!state.isLoading)

        // External mutation is still picked up immediately by silent refresh.
        store.reminders.append(ReminderItem(id: "r-ext", listID: "inbox", title: "External"))
        await state.refresh(showLoading: false, includeCalendarIfFresh: false)
        #expect(state.reminder(for: "r-ext")?.title == "External")
        #expect(state.sidebarBadgeCount(for: .inbox) == 2)
    }
}
