import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct TrashTests {
    private func loaded(_ items: [ReminderItem]) async -> (AppState, MockRemindersStore) {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "in", title: "提醒事项", isDefault: true),
                       ReminderList(id: "w", title: "工作/网站")]
        store.reminders = items
        let state = AppState(store: store)
        await state.bootstrap()
        return (state, store)
    }

    @Test func roundTripAcrossRestartPreservesIdentityAndFields() async throws {
        let now = Date()
        let item = ReminderItem(id: "a", externalID: "ref", listID: "w", title: "定期校对",
                                notesBody: "第一行\n第二行", checklist: [ChecklistItem(title: "复核")],
                                tags: ["文档"], dueDate: now, hasDueTime: true, startDate: now,
                                deadlineDate: now, priority: .high, recurrence: .weekly,
                                url: URL(string: "https://example.com"))
        let (state, store) = await loaded([item])
        await state.deleteItem(id: item.id)
        #expect(store.deleteCallCount == 0)
        let record = try #require(store.reminders.first)
        #expect(record.isCompleted && record.recurrenceRule == nil)
        #expect(NotesCodec.parse(record.encodedNotes).body == record.notesBody)
        let fresh = AppState(store: store)
        await fresh.bootstrap()
        let entry = try #require(fresh.bridge.trashEntries.first)
        #expect(entry.item == item)
        #expect(fresh.sidebarBadgeCount(for: .trash) == 1)
        #expect(fresh.quickFindResults(query: "定期校对").isEmpty)
        #expect(fresh.reminders.isEmpty)
        #expect(fresh.logbookPage(limit: 10).totalCount == 0)
        #expect(fresh.matrixSections().flatMap(\.visibleItems).isEmpty)
        let report = WeeklyMarkdownReport(items: fresh.reminders, lists: fresh.lists,
                                          options: .init(year: Calendar.current.component(.year, from: now)))
        #expect(report.count == 0)
        await fresh.restoreFromTrash(entry)
        await fresh.restoreFromTrash(entry)
        await fresh.refresh()
        #expect(fresh.bridge.trashEntries.isEmpty)
        #expect(store.reminders == [item])
        #expect(fresh.reminders == [item])
    }

    @Test func canceledAndCompletedStayInHistoryOnRestore() async throws {
        let date = Date(timeIntervalSince1970: 1_720_000_000)
        var item = ReminderItem(id: "c", listID: "in", title: "记录", isCompleted: true, completionDate: date)
        item.setCanceled(true)
        let (state, store) = await loaded([item])
        await state.deleteItem(id: "c")
        await state.undo()
        #expect(store.reminders == [item])
        #expect(state.bridge.trashEntries.isEmpty)
        await state.redo()
        let entry = try #require(state.bridge.trashEntries.first)
        await state.restoreFromTrash(entry)
        #expect(store.reminders == [item])
        #expect(!state.canUndo)
        #expect(!state.canRedo)
    }

    @Test func bulkDeleteManualRestoreAndUndoDoNotDuplicate() async throws {
        let (state, store) = await loaded(["a","b","c"].map { ReminderItem(id: $0, listID: "in", title: $0) })
        state.selectedDestination = .smart(.anytime)
        state.selectAllVisible()
        await state.deleteSelected()
        #expect(state.bridge.trashEntries.count == 3)
        #expect(state.reminders.isEmpty)
        let one = try #require(state.bridge.trashEntries.first)
        await state.restoreFromTrash(one)
        await state.undo()
        #expect(state.bridge.trashEntries.isEmpty)
        #expect(state.reminders.count == 3)
        await state.redo()
        #expect(state.bridge.trashEntries.count == 2)
        #expect(state.reminders.map(\.id) == [one.id])
        #expect(store.reminders.count == 3)
    }

    @Test func restoreParentReconnectsOnlyUnassignedChildren() async throws {
        let parent = ReminderItem(id: "p", externalID: "external", listID: "w", title: "项目")
        let child = ReminderItem(id: "c", parentReminderID: "external", listID: "w", title: "原子任务")
        let other = ReminderItem(id: "p2", listID: "w", title: "其他任务")
        let (state, _) = await loaded([parent, child, other])
        await state.deleteItem(id: parent.id)
        #expect(state.reminder(for: child.id)?.parentReminderID == nil)
        await state.undo()
        #expect(state.reminder(for: child.id)?.parentReminderID == "external")
        await state.redo()
        let entry = try #require(state.bridge.trashEntries.first)
        await state.setParentReminder(childIDs: ["c"], parentID: "p2")
        await state.restoreFromTrash(entry)
        #expect(state.reminder(for: child.id)?.parentReminderID == other.stableLinkID)
    }

    @Test func parentAndChildRestoredSeparatelyKeepLinkInEitherOrder() async throws {
        for parentFirst in [true, false] {
            let parent = ReminderItem(id: "p", externalID: "parent", listID: "w", title: "父任务")
            let child = ReminderItem(id: "c", parentReminderID: "parent", listID: "w", title: "子任务")
            let (state, store) = await loaded([parent, child])
            state.selectedDestination = .project("w")
            state.selectAllVisible()
            await state.deleteSelected()
            #expect(state.bridge.trashEntries.count == 2)
            await state.undo()
            await state.redo()
            let fresh = AppState(store: store)
            await fresh.bootstrap()
            for id in parentFirst ? ["p", "c"] : ["c", "p"] {
                let entry = try #require(fresh.bridge.trashEntries.first { $0.id == id })
                await fresh.restoreFromTrash(entry)
            }
            #expect(fresh.directSubtasks(of: "p").map(\.id) == ["c"])
        }
    }

    @Test func failuresAndStaleRequestsLeaveTasksIntact() async throws {
        let item = ReminderItem(id: "a", listID: "in", title: "测试")
        let (state, store) = await loaded([item])
        store.failUpdateError = RemindersStoreError.listNotModifiable
        await state.deleteItem(id: "a")
        #expect(state.bridge.trashEntries.isEmpty && state.reminders == [item])
        store.failUpdateError = nil
        await state.deleteItem(id: "a")
        let entry = try #require(state.bridge.trashEntries.first)
        store.failUpdateError = RemindersStoreError.listNotModifiable
        await state.restoreFromTrash(entry)
        #expect(state.bridge.trashEntries.count == 1 && state.reminders.isEmpty)
        store.failUpdateError = nil
        store.failDeleteError = RemindersStoreError.listNotModifiable
        await state.permanentlyDelete(entry)
        #expect(state.bridge.trashEntries.count == 1 && store.reminders.count == 1)
        store.failDeleteError = nil
        await state.restoreFromTrash(entry)
        await state.deleteItem(id: "a")
        await state.permanentlyDelete(entry)
        #expect(state.bridge.trashEntries.count == 1 && store.reminders.count == 1)
        let latest = try #require(state.bridge.trashEntries.first)
        await state.permanentlyDelete(latest)
        await state.undo()
        #expect(state.bridge.trashEntries.isEmpty && store.reminders.isEmpty && state.reminders.isEmpty)
    }

    @Test func legacySomedayAndMalformedNotesAreNeverTreatedAsTrash() async {
        let item = ReminderItem(id: "a", listID: "in", title: "旧任务",
                                notesBody: "[thingsreminders:trash:v1:bad]", tags: ["某天"])
        let (state, _) = await loaded([item])
        #expect(state.bridge.trashEntries.isEmpty)
        #expect(state.somedayReminders() == [item])
        #expect(!state.allSidebarDestinations().contains(.smart(.someday)))
        #expect(state.quickFindResults(query: "某天").contains { $0.id == "dest:smart:someday" })
        state.selectedDestination = .smart(.trash)
        #expect(state.visibleOrderedItemIDs().isEmpty)
        #expect(await state.addInlineTask("不允许") == false)
        #expect(await state.handleDrop(.tasks(["a"]), ontoSmartList: .trash) == false)
        #expect(state.reminders == [item])
    }
}
