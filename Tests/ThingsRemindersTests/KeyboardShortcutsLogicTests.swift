import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
@Suite("Keyboard Shortcuts Logic Tests")
struct KeyboardShortcutsLogicTests {
    private let calendar: Calendar
    private let now: Date

    init() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        self.calendar = cal
        self.now = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10, minute: 0))!
    }

    private func makeState() async -> AppState {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "提醒事项", colorHex: "#509CFF", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853", isDefault: false),
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "work", title: "任务 A", tags: ["工作"], dueDate: calendar.startOfDay(for: now), creationDate: now),
            ReminderItem(id: "b", listID: "work", title: "任务 B", tags: ["写作"], creationDate: now.addingTimeInterval(-60)),
            ReminderItem(id: "c", listID: "work", title: "任务 C", tags: ["工作", "紧急"], creationDate: now.addingTimeInterval(-120)),
            ReminderItem(id: "d", listID: "inbox", title: "任务 D", creationDate: now.addingTimeInterval(-180)),
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .area("工作")
        return state
    }

    @Test func multiSelectionAndEdgeCommands() async {
        let state = await makeState()
        state.selectFirst()
        #expect(state.activeSelectedIDs == ["a"])

        state.extendSelection(delta: 1)
        #expect(state.activeSelectedIDs == ["a", "b"])

        state.selectLast()
        #expect(state.activeSelectedIDs == ["c"])

        state.extendSelectionToEdge(top: true)
        #expect(state.activeSelectedIDs == ["a", "b", "c"])

        state.clearSelection()
        #expect(state.activeSelectedIDs.isEmpty)

        state.selectAllVisible()
        #expect(state.activeSelectedIDs == ["a", "b", "c"])
    }

    @Test func scheduleShortcutsAndDateShifting() async {
        let state = await makeState()
        state.selectSingle(id: "b")

        await state.scheduleSelectedToday(now: now, calendar: calendar)
        #expect(state.reminder(for: "b")?.dueDate == calendar.startOfDay(for: now))
        #expect(state.reminder(for: "b")?.hasEveningTag == false)

        await state.scheduleSelectedEvening(now: now, calendar: calendar)
        #expect(state.reminder(for: "b")?.hasEveningTag == true)

        await state.shiftSelectedDueDate(days: 1, now: now, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        #expect(state.reminder(for: "b")?.dueDate == tomorrow)

        await state.shiftSelectedDueDate(days: 7, now: now, calendar: calendar)
        let plus8 = calendar.date(byAdding: .day, value: 8, to: calendar.startOfDay(for: now))!
        #expect(state.reminder(for: "b")?.dueDate == plus8)

        await state.scheduleSelectedSomeday()
        #expect(state.reminder(for: "b")?.isSomeday == true)
        #expect(state.reminder(for: "b")?.dueDate == nil)

        await state.scheduleSelectedAnytime()
        #expect(state.reminder(for: "b")?.isSomeday == false)
        #expect(state.reminder(for: "b")?.dueDate == nil)
    }

    @Test func batchCompleteCancelDuplicateMoveDelete() async {
        let state = await makeState()
        state.selectAllVisible()

        await state.toggleCompleteSelected()
        #expect(state.reminder(for: "a")?.isCompleted == true)
        #expect(state.reminder(for: "b")?.isCompleted == true)
        #expect(state.reminder(for: "c")?.isCompleted == true)

        // Re-select c and reopen via toggle
        state.selectSingle(id: "c")
        await state.toggleCompleteSelected()
        #expect(state.reminder(for: "c")?.isCompleted == false)

        // Cancel c
        await state.cancelSelected()
        #expect(state.reminder(for: "c")?.isCompleted == true)
        #expect(state.reminder(for: "c")?.tags.contains("canceled") == true)

        // Duplicate c
        let beforeCount = state.reminders.count
        await state.duplicateSelected()
        #expect(state.reminders.count == beforeCount + 1)

        // Move duplicated item to inbox
        await state.moveSelected(toListID: "inbox")
        let movedID = state.activeSelectedIDs.first
        #expect(state.reminder(for: movedID)?.listID == "inbox")

        // Delete selected item
        if let movedID {
            state.selectedDestination = .smart(.inbox)
            state.selectSingle(id: movedID)
            await state.deleteSelected()
            #expect(state.reminder(for: movedID) == nil)
        }
    }

    @Test func clipboardPasteAndCopyMoveHere() async {
        let state = await makeState()
        await state.createTasksFromClipboardText("第一项\n\n- 第二项\n* [ ] 第三项", now: now, calendar: calendar)
        let titles = Set(state.reminders.map(\.title))
        #expect(titles.contains("第一项"))
        #expect(titles.contains("第二项"))
        #expect(titles.contains("第三项"))

        state.selectSingle(id: "a")
        let copied = state.copySelectedSummary()
        #expect(copied == "任务 A")

        state.selectedDestination = .smart(.inbox)
        await state.moveCopiedHere(now: now, calendar: calendar)
        #expect(state.reminder(for: "a")?.listID == "inbox")
    }

    @Test func navigationHistoryParentListAndSidebarCycle() async {
        let state = await makeState()
        state.selectedDestination = .smart(.today)
        state.selectedDestination = .smart(.upcoming)
        #expect(state.canGoBack)

        state.goBack()
        #expect(state.selectedDestination == .smart(.today))

        state.selectedDestination = .smart(.anytime)
        state.selectSingle(id: "b")
        state.showSelectedInParentList()
        #expect(state.selectedDestination == .area("工作"))
        #expect(state.selectedReminderID == "b")

        let destinations = state.allSidebarDestinations()
        let before = destinations.firstIndex(of: state.selectedDestination)!
        state.navigateSidebar(delta: -1)
        let after = destinations.firstIndex(of: state.selectedDestination)!
        #expect(after == (before - 1 + destinations.count) % destinations.count)
    }

    @Test func tagToggleRenameDeleteAndClearFilter() async {
        let state = await makeState()
        state.selectedTagFilter = "工作"
        state.clearTagFilter()
        #expect(state.selectedTagFilter == nil)

        state.selectSingle(id: "b")
        await state.toggleTagOnSelected("重点")
        #expect(state.reminder(for: "b")?.tags.contains("重点") == true)

        await state.renameTagGlobally(from: "工作", to: "项目")
        #expect(state.reminder(for: "a")?.tags.contains("项目") == true)
        #expect(state.reminder(for: "a")?.tags.contains("工作") == false)

        await state.deleteTagGlobally("项目")
        #expect(state.reminder(for: "a")?.tags.contains("项目") == false)
    }

    @Test func inboxTransitionFlowLeavesAndReturnsToInbox() async {
        let state = await makeState()
        state.selectedDestination = .smart(.inbox)
        #expect(state.inboxReminders(now: now, calendar: calendar).map(\.id) == ["d"])

        // Scheduling to Today removes from Inbox
        state.selectSingle(id: "d")
        await state.scheduleSelectedToday(now: now, calendar: calendar)
        #expect(state.inboxReminders(now: now, calendar: calendar).isEmpty)

        // Move back to Inbox clears date/tags
        state.selectSingle(id: "d")
        await state.moveSelectedToInbox()
        #expect(state.inboxReminders(now: now, calendar: calendar).map(\.id) == ["d"])
        #expect(state.reminder(for: "d")?.dueDate == nil)

        // Explicitly moving to Anytime (⌘R) removes from Inbox and shows in Anytime
        state.selectSingle(id: "d")
        await state.scheduleSelectedAnytime()
        #expect(state.inboxReminders(now: now, calendar: calendar).isEmpty)
        #expect(state.anytimeSections(now: now, calendar: calendar).flatMap(\.items).contains { $0.id == "d" })

        // Return to Inbox, then move to categorized list -> leaves Inbox
        state.selectSingle(id: "d")
        await state.moveSelectedToInbox()
        #expect(state.inboxReminders(now: now, calendar: calendar).map(\.id) == ["d"])

        state.selectSingle(id: "d")
        await state.moveSelected(toListID: "work")
        #expect(state.inboxReminders(now: now, calendar: calendar).isEmpty)
    }

    @Test func pureTextAreaAndProjectListWorkflow() async {
        let state = await makeState()

        // Create a Project inside existing Area "工作" -> creates native list "工作/v2.0 发布"
        await state.createProject(title: "v2.0 发布", inAreaName: "工作")
        guard case .project(let projListID) = state.selectedDestination else {
            Issue.record("Expected navigation to new project list")
            return
        }
        #expect(state.projectList(for: projListID)?.title == "工作/v2.0 发布")
        #expect(state.projectList(for: projListID)?.areaName == "工作")
        #expect(state.projectList(for: projListID)?.displayTitle == "v2.0 发布")
        #expect(state.areaGroup(named: "工作")?.projectLists.map(\.id) == [projListID])

        // Tasks created inside the project live directly in that native list with clean notes
        await state.createNewTaskInCurrentContext()
        let firstTaskID = state.selectedReminderID!
        #expect(state.reminder(for: firstTaskID)?.listID == projListID)
        #expect(state.reminder(for: firstTaskID)?.encodedNotes == nil)

        await state.createNewTaskInCurrentContext()
        let secondTaskID = state.selectedReminderID!

        let tasks = state.projectTasks(for: projListID)
        #expect(Set(tasks.map(\.id)) == [firstTaskID, secondTaskID])

        // Progress pie tracks completion
        await state.toggleComplete(id: firstTaskID)
        let progress = state.listProgress(for: projListID)
        #expect(progress.completed == 1)
        #expect(progress.total == 2)

        // Move existing Inbox task directly into the project list -> leaves Inbox
        state.selectedDestination = .smart(.inbox)
        state.selectSingle(id: "d")
        await state.moveSelected(toListID: projListID)
        #expect(state.reminder(for: "d")?.listID == projListID)
        #expect(state.inboxReminders(now: now, calendar: calendar).isEmpty)

        // Rename project updates only the suffix in "工作/..."
        await state.renameProject(listID: projListID, toNewProjectTitle: "v2.1 发布")
        #expect(state.projectList(for: projListID)?.title == "工作/v2.1 发布")

        // Move project to new virtual Area "生活" -> updates list prefix to "生活/v2.1 发布"
        await state.moveProject(listID: projListID, toAreaName: "生活")
        #expect(state.projectList(for: projListID)?.title == "生活/v2.1 发布")
        #expect(state.areaGroup(named: "生活")?.directList == nil)
        #expect(state.areaGroup(named: "生活")?.projectLists.map(\.id) == [projListID])

        // Creating a direct task in virtual Area "生活" creates plain list "生活" on demand
        state.selectedDestination = .area("生活")
        await state.createNewTaskInCurrentContext()
        #expect(state.areaGroup(named: "生活")?.directList?.title == "生活")

        // Renaming Area "生活" -> "个人" renames both direct list and project prefix
        await state.renameArea(from: "生活", to: "个人", colorHex: "#FF6B6B")
        #expect(state.areaGroup(named: "个人")?.directList?.title == "个人")
        #expect(state.projectList(for: projListID)?.title == "个人/v2.1 发布")
        #expect(state.areaGroup(named: "生活") == nil)
    }

    @Test func externalRefreshIsDeferredWhileCardExpanded() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "提醒事项", colorHex: "#509CFF", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853", isDefault: false),
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "work", title: "任务 A", creationDate: now),
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        let initialFetches = store.fetchCount

        // Expand card, then simulate an external EventKit change notification
        state.expandedReminderID = "a"
        store.simulateExternalChange()
        try? await Task.sleep(for: .milliseconds(350))
        #expect(store.fetchCount == initialFetches)

        // Collapse card -> deferred refresh runs after debounce
        state.expandedReminderID = nil
        try? await Task.sleep(for: .milliseconds(400))
        #expect(store.fetchCount == initialFetches + 1)
    }
}
