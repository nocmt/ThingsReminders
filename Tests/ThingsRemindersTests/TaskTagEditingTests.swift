import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct TaskTagEditingTests {
    private func makeState() async -> (AppState, MockRemindersStore) {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "work", title: "工作"),
            ReminderList(id: "shared", title: "共享", allowsContentModifications: false)
        ]
        store.reminders = [
            ReminderItem(id: "a", listID: "work", title: "验收", notesBody: "检查 #Review 与 #review\nhttps://example.org/#review #abc123",
                         checklist: [ChecklistItem(title: "截图")], tags: ["Review", "保留", ReminderItem.pinTag]),
            ReminderItem(id: "b", listID: "work", title: "交付", tags: ["Review"]),
            ReminderItem(id: "c", listID: "shared", title: "只读", tags: ["Review"])
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        return (state, store)
    }

    @Test func deletingInlineTextDoesNotRecreateMetadata() async throws {
        let (state, _) = await makeState()
        #expect(await state.editTaskText(id: "a", notes: "检查 #review"))
        #expect(state.reminder(for: "a")?.displayTags == ["Review", "保留"])
        #expect(await state.editTaskText(id: "a", notes: "检查 #验收"))
        await state.refresh()
        let saved = try #require(state.reminder(for: "a"))
        #expect(saved.displayTags == ["保留", "验收"])
        #expect(saved.isPinned)
        #expect(Set(NotesCodec.parse(saved.encodedNotes).tags) == ["保留", "验收", ReminderItem.pinTag])
        #expect(await state.editTaskText(id: "a", notes: ""))
        #expect(state.reminder(for: "a")?.displayTags == ["保留"])
    }

    @Test func removeOnlyFromOneTaskWithDraftAndUndo() async throws {
        let (state, store) = await makeState()
        state.selectSingle(id: "b")
        let original = try #require(state.reminder(for: "a"))
        #expect(await state.editTaskText(id: "a", notes: original.notesBody + "\n刚输入的内容", removingTag: "review"))
        let saved = try #require(state.reminder(for: "a"))
        #expect(saved.displayTags == ["保留"])
        #expect(saved.notesBody == "检查 与\nhttps://example.org/#review #abc123\n刚输入的内容")
        #expect(saved.isPinned && saved.checklist == original.checklist)
        #expect(NotesCodec.parse(saved.encodedNotes).tags == ["保留", ReminderItem.pinTag])
        #expect(state.reminder(for: "b")?.displayTags == ["Review"])
        #expect(await state.editTaskText(id: "c", removingTag: "Review") == false)
        #expect(store.updateCallCount == 1)
        await state.undo()
        #expect(state.reminder(for: "a") == original)
        await state.redo()
        #expect(state.reminder(for: "a") == saved)
    }

    @Test func deletingATagOnlyLineAfterAutosave() async throws {
        let (state, _) = await makeState()
        let editorText = "正文\n#新标签"
        let parsed = NotesCodec.parse(editorText)
        #expect(parsed.body == "正文")
        #expect(await state.editTaskText(id: "b", notes: parsed.body))
        state.selectSingle(id: "b")
        await state.ensureTagOnSelected("新标签")
        #expect(await state.editTaskText(id: "b", notes: "正文\n", previousNotes: editorText))
        #expect(state.reminder(for: "b")?.displayTags == ["Review"])
        #expect(!state.allKnownTags.contains("新标签"))
    }

    @Test func expandedDraftRemovesTagFromBothPlaces() {
        var draft = ReminderItem(id: "d", listID: "work", title: "测试", tags: ["保留"])
        draft.editNotes("需要 #确认")
        #expect(draft.displayTags == ["保留", "确认"])
        draft.removeTag("确认")
        #expect(draft.notesBody == "需要")
        #expect(NotesCodec.parse(draft.encodedNotes).tags == ["保留"])
    }
}
