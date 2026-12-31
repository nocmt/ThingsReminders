import Foundation
import Testing
@testable import ThingsRemindersCore

@Suite("Subtasks Tests")
struct SubtasksTests {
    @MainActor
    @Test func trashOneChildWhileInspectingParentAndRestoreIt() async throws {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作/验收")]
        store.reminders = [ReminderItem(id: "root", listID: "work", title: "验收")]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .project("work")
        state.selectSingle(id: "root")
        let a = await state.createSubtask(title: "截图", parentID: "root")
        let b = await state.createSubtask(title: "反馈", parentID: "root")
        let child = try #require(a)
        let sibling = try #require(b)
        await state.deleteItem(id: child.id)
        #expect(state.selectedReminderID == "root")
        #expect(state.directSubtasks(of: "root").map(\.id) == [sibling.id])
        #expect(state.bridge.trashEntries.map(\.id) == [child.id])
        await state.undo()
        #expect(state.directSubtasks(of: "root").count == 2)
        await state.redo()
        let fresh = AppState(store: store)
        await fresh.bootstrap()
        let entry = try #require(fresh.bridge.trashEntries.first)
        await fresh.restoreFromTrash(entry)
        #expect(Set(fresh.directSubtasks(of: "root").map(\.id)) == [child.id, sibling.id])
        #expect(fresh.bridge.trashEntries.isEmpty)
    }

    @Test("NotesCodec round-trips [parent:<id>] cleanly without leaking into body")
    func notesCodecParentMarkerRoundTrip() {
        let deadline = NotesCodec.parseDeadlineDate("2026-12-31")!
        let encoded = NotesCodec.encode(
            body: "联系供应商确认报价",
            checklist: [ChecklistItem(title: "发邮件", isCompleted: true)],
            tags: ["采购"],
            deadlineDate: deadline,
            parentReminderID: "EXT-PARENT-123"
        )
        #expect(encoded?.contains("[parent:EXT-PARENT-123]") == true)

        let parsed = NotesCodec.parse(encoded)
        #expect(parsed.body == "联系供应商确认报价")
        #expect(parsed.checklist.count == 1)
        #expect(parsed.tags == ["采购"])
        #expect(parsed.parentReminderID == "EXT-PARENT-123")
        #expect(parsed.deadlineDate != nil)
    }

    @Test("Creating subtasks inherits list, tracks progress, and supports undo")
    @MainActor
    func createSubtaskAndUndo() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
        ]
        let parent = ReminderItem(
            id: "p1",
            externalID: "ext-p1",
            listID: "work",
            title: "季度汇报"
        )
        store.reminders = [parent]

        let state = AppState(store: store)
        await state.bootstrap()

        let sub1 = await state.createSubtask(title: "整理数据", parentID: "p1")
        let sub2 = await state.createSubtask(title: "写PPT", parentID: "p1")
        #expect(sub1?.listID == "work")
        #expect(sub1?.parentReminderID == "ext-p1")
        #expect(sub2?.parentReminderID == "ext-p1")
        #expect(state.subtaskProgress(for: "p1") == (0, 2))

        await state.toggleComplete(id: sub1!.id)
        #expect(state.subtaskProgress(for: "p1") == (1, 2))

        await state.toggleComplete(id: sub1!.id) // undo toggle complete via redo/toggle
        // Undo sub2 creation? No, last undo is toggleComplete; undo it twice is covered elsewhere.
        await state.undo()
        #expect(state.subtaskProgress(for: "p1") == (1, 2))
    }

    @Test("displayEntries nests children, deduplicates, honors collapse, and hides from Inbox")
    @MainActor
    func displayEntriesAndInboxProtection() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
        ]
        let today = Calendar.current.startOfDay(for: Date())
        let inboxParent = ReminderItem(id: "ip", externalID: "ext-ip", listID: "inbox", title: "今日父任务", dueDate: today)
        let inboxChild = ReminderItem(id: "ic", parentReminderID: "ext-ip", listID: "inbox", title: "未排期子待办")
        let workParent = ReminderItem(id: "wp", externalID: "ext-wp", listID: "work", title: "大项目任务")
        let workChild = ReminderItem(id: "wc", parentReminderID: "ext-wp", listID: "work", title: "今日子待办", dueDate: today)
        store.reminders = [inboxParent, inboxChild, workParent, workChild]

        let state = AppState(store: store)
        await state.bootstrap()

        // Unscheduled child of Today-scheduled parent MUST NOT pollute Inbox.
        #expect(!state.isInInbox(inboxChild))
        #expect(state.inboxReminders().isEmpty)
        #expect(state.sidebarBadgeCount(for: .inbox) == 0)

        // Today daytime nests unscheduled child under its Today parent,
        // and shows scheduled child of unscheduled Work parent as root with breadcrumb.
        let todayItems = state.todayDaytimeReminders()
        let entries = state.displayEntries(for: todayItems, includeCompletedChildren: false)
        #expect(entries.count == 3)

        let parentEntry = entries.first { $0.id == "ip" }
        let nestedChildEntry = entries.first { $0.id == "ic" }
        let standaloneChildEntry = entries.first { $0.id == "wc" }
        #expect(parentEntry?.depth == 0)
        #expect(nestedChildEntry?.depth == 1)
        #expect(nestedChildEntry?.isNestedUnderParent == true)
        #expect(standaloneChildEntry?.depth == 0)
        #expect(standaloneChildEntry?.isNestedUnderParent == false)
        #expect(standaloneChildEntry?.parentReminder?.title == "大项目任务")

        // Collapsing hides nested children.
        state.toggleSubtasksCollapsed(for: "ip")
        let collapsedEntries = state.displayEntries(for: todayItems, includeCompletedChildren: false)
        #expect(!collapsedEntries.contains(where: { $0.id == "ic" }))

        // Logbook (allowNesting: false) stays flat with parent breadcrumb preserved.
        let logbookEntries = state.displayEntries(for: [inboxChild], includeCompletedChildren: true, allowNesting: false)
        #expect(logbookEntries.first?.depth == 0)
        #expect(logbookEntries.first?.isNestedUnderParent == false)
        #expect(logbookEntries.first?.parentReminder?.title == "今日父任务")
    }

    @Test("setParentReminder blocks cycles, moves parent with descendants, and detaches on delete")
    @MainActor
    func cyclesMoveAndDeleteCoherence() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
            ReminderList(id: "life", title: "生活", colorHex: "#509CFF"),
        ]
        let a = ReminderItem(id: "a", externalID: "ext-a", listID: "work", title: "A")
        let b = ReminderItem(id: "b", externalID: "ext-b", listID: "inbox", title: "B")
        store.reminders = [a, b]

        let state = AppState(store: store)
        await state.bootstrap()

        // Nest B under A (moves B to "work").
        await state.setParentReminder(childIDs: ["b"], parentID: "a")
        #expect(state.reminder(for: "b")?.parentReminderID == "ext-a")
        #expect(state.reminder(for: "b")?.listID == "work")

        // Cycle attempts (A -> A and A -> B) are ignored.
        await state.setParentReminder(childIDs: ["a"], parentID: "a")
        #expect(state.reminder(for: "a")?.parentReminderID == nil)
        await state.setParentReminder(childIDs: ["a"], parentID: "b")
        #expect(state.reminder(for: "a")?.parentReminderID == nil)

        // Moving parent A to "life" also moves child B to "life".
        await state.moveItem(id: "a", toListID: "life")
        #expect(state.reminder(for: "a")?.listID == "life")
        #expect(state.reminder(for: "b")?.listID == "life")

        // Deleting parent A detaches child B instead of leaving stale parent link.
        await state.deleteItem(id: "a")
        #expect(state.reminder(for: "a") == nil)
        #expect(state.reminder(for: "b")?.parentReminderID == nil)
    }

    @Test("Converting parent with real subtasks to Project promotes them and supports undo")
    @MainActor
    func convertParentWithSubtasksToProject() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
        ]
        let due = Calendar.current.startOfDay(for: Date())
        let parent = ReminderItem(id: "p1", externalID: "ext-p1", listID: "work", title: "新产品上线")
        let sub = ReminderItem(
            id: "s1",
            parentReminderID: "ext-p1",
            listID: "work",
            title: "准备上线公告",
            notesBody: "附带链接 https://example.com",
            tags: ["营销"],
            dueDate: due
        )
        store.reminders = [parent, sub]

        let state = AppState(store: store)
        await state.bootstrap()

        let proj = await state.convertReminderToProject(id: "p1")
        #expect(proj?.title == "工作/新产品上线")
        let migrated = state.reminder(for: "s1")
        #expect(migrated?.listID == proj?.id)
        #expect(migrated?.parentReminderID == nil)
        #expect(migrated?.dueDate == due)
        #expect(migrated?.notesBody == "附带链接 https://example.com")
        #expect(migrated?.tags == ["营销"])

        await state.undoToastAction()
        #expect(state.projectList(for: proj!.id) == nil)
        let restoredParent = state.reminders.first(where: { $0.title == "新产品上线" })
        #expect(restoredParent != nil)
        let revertedSub = state.reminder(for: "s1")
        #expect(revertedSub?.listID == "work")
        #expect(revertedSub?.parentReminderID == restoredParent?.stableLinkID)
    }
}
