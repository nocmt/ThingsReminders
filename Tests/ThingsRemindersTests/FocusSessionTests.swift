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

struct FocusStopwatchDialTests {
    @Test func startsAtTwelveAndFadesOlderTicks() {
        #expect(FocusStopwatchDial.headTick(for: 0) == nil)
        #expect(FocusStopwatchDial.headTick(for: 4) == 3)
        #expect((0..<4).allSatisfy { FocusStopwatchDial.isTickActive($0, elapsed: 4) })
        #expect(FocusStopwatchDial.opacity(for: 0, elapsed: 4)
                < FocusStopwatchDial.opacity(for: 3, elapsed: 4))
        #expect((4..<60).allSatisfy { !FocusStopwatchDial.isTickActive($0, elapsed: 4) })

        #expect(FocusStopwatchDial.headTick(for: 13) == 12)
        #expect(!FocusStopwatchDial.isTickActive(0, elapsed: 13))
        #expect((1...12).allSatisfy { FocusStopwatchDial.isTickActive($0, elapsed: 13) })
    }

    @Test func wrapsTwelveTickWindowAtSixtySeconds() {
        #expect(FocusStopwatchDial.headTick(for: 60) == 59)
        #expect((48..<60).allSatisfy { FocusStopwatchDial.isTickActive($0, elapsed: 60) })
        #expect(!FocusStopwatchDial.isTickActive(47, elapsed: 60))

        #expect(FocusStopwatchDial.headTick(for: 61) == 0)
        #expect((49..<60).allSatisfy { FocusStopwatchDial.isTickActive($0, elapsed: 61) })
        #expect(FocusStopwatchDial.isTickActive(0, elapsed: 61))
        #expect(!FocusStopwatchDial.isTickActive(1, elapsed: 61))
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
        state.finishFocus(now: start.addingTimeInterval(360))
        #expect(state.focusSessions.count == 1)
        #expect(state.focusSessions.first?.duration == 300)
        #expect(state.focusTaskID == nil)
        #expect(try FocusSessionStore(baseDirectory: root).load().count == 1)
    }

    @Test func discardsShortSessionAndWarnsOnlyOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "task", listID: "work", title: "写周报")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        state.startFocus(taskID: "task", mode: .stopwatch, now: start)
        state.finishFocus(now: start.addingTimeInterval(299))
        #expect(state.focusSessions.isEmpty)
        #expect(state.showsShortFocusWarning)
        #expect(state.bridge.hasShownShortFocusWarning)
        state.dismissShortFocusWarning()

        state.startFocus(taskID: "task", mode: .pomodoro, now: start)
        state.finishFocus(now: start.addingTimeInterval(299))
        #expect(state.focusSessions.isEmpty)
        #expect(!state.showsShortFocusWarning)
    }

    @Test func preselectedTaskDoesNotTriggerShortSessionWarning() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "task", listID: "work", title: "写周报")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        state.setFocusTask(id: "task")
        state.startFocus(taskID: "task", mode: .stopwatch, now: start)

        #expect(state.focusIsRunning)
        #expect(!state.showsShortFocusWarning)
        #expect(!state.bridge.hasShownShortFocusWarning)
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

    @Test func usesConfiguredPomodoroDuration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作")]
        store.reminders = [ReminderItem(id: "task", listID: "work", title: "写周报")]
        let state = AppState(store: store, focusStore: FocusSessionStore(baseDirectory: root))
        await state.bootstrap()
        state.focusPomodoroMinutes = 45
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        state.startFocus(taskID: "task", mode: .pomodoro, now: start)
        #expect(state.focusTargetDuration == 2_700)
        state.finishFocus(now: start.addingTimeInterval(2_699))
        #expect(state.focusSessions.first?.completed == false)

        state.startFocus(taskID: "task", mode: .pomodoro, now: start)
        state.finishFocus(now: start.addingTimeInterval(2_700))
        #expect(state.focusSessions.last?.completed == true)
    }
}
