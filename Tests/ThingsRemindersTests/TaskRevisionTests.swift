import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor struct TaskRevisionTests {
    @Test func linkAndRevision() async throws {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "默认", isDefault: true)]
        let item = ReminderItem(id: "abc", externalID: "中文/+?=a", listID: "inbox", title: "准备发布")
        store.reminders = [item]
        let state = AppState(store: store)
        await state.bootstrap()
        let links = NotesLinkDetector.detectLinks(in: "[发布](\(item.taskLink))\n\(item.taskLink)")
        #expect(links.count == 2)
        await state.openTaskLink(try #require(links.first?.url))
        #expect(state.selectedReminderID == item.id)
        state.expandedReminderID = nil
        let saved = await state.applyRevision(.checklist, text: "构建\n构建\n公证", to: item)
        #expect(saved && state.reminder(for: item.id)?.checklist.count == 2)
        let stale = await state.applyRevision(.notes, text: "旧内容", to: item)
        #expect(!stale)
        await state.undo()
        let added = await state.applyRevision(.subtasks, text: "构建\n公证", to: item)
        #expect(added && state.directSubtasks(of: item.id).count == 2)
        await state.undo()
        #expect(state.directSubtasks(of: item.id).isEmpty)
    }

    @Test func pasteUndoAndRedo() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "默认", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()
        await state.createTasksFromClipboardText("1. 准备发布\n  - [ ] 测试\n  - [x] 检查")
        #expect(store.reminders.count == 3)
        await state.undo()
        #expect(store.reminders.isEmpty)
        await state.redo()
        let parent = store.reminders.first { $0.title == "准备发布" }
        #expect(state.directSubtasks(of: parent?.id ?? "").count == 2)
    }
}
