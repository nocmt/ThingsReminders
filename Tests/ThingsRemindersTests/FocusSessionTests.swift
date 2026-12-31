import Foundation
import Testing
@testable import ThingsRemindersCore

struct FocusSessionStoreTests {
    @Test func persistsSessions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FocusSessionStore(baseDirectory: root)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = FocusSession(taskID: "task", taskTitle: "写周报", mode: .pomodoro,
                                   startedAt: start, endedAt: start.addingTimeInterval(1500),
                                   duration: 1500, completed: true)
        #expect(try store.append(session) == [session])
        #expect(try FocusSessionStore(baseDirectory: root).load() == [session])
    }
}

@MainActor
struct FocusAppStateTests {
    @Test func pausesResumesAndRecordsElapsedTime() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "task", listID: "work", title: "写周报")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        state.startFocus(taskID: "task", mode: .stopwatch, now: start)
        #expect(state.selectedDestination == .smart(.focus))
        #expect(state.focusIsRunning)
        #expect(state.focusElapsed(at: start.addingTimeInterval(60)) == 60)

        state.pauseFocus(now: start.addingTimeInterval(60))
        #expect(!state.focusIsRunning)
        state.resumeFocus(now: start.addingTimeInterval(120))
        state.finishFocus(now: start.addingTimeInterval(180))
        #expect(state.focusSessions.count == 1)
        #expect(state.focusSessions.first?.duration == 120)
        #expect(state.focusTaskID == nil)
        #expect(try FocusSessionStore(baseDirectory: root).load().count == 1)
    }

    @Test func pomodoroCompletesAtTarget() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "task", listID: "work", title: "写周报")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        state.startFocus(taskID: "task", mode: .pomodoro, now: start)
        state.finishFocus(now: start.addingTimeInterval(1500))
        #expect(state.focusSessions.first?.completed == true)
        #expect(state.focusSessions.first?.duration == 1500)
    }
}
