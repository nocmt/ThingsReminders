import Foundation

public enum RemindersAuthState: Equatable, Sendable {
    case notDetermined
    case fullAccess
    case denied
    case restricted
}

public enum CalendarAuthState: Equatable, Sendable {
    case notDetermined
    case fullAccess
    case denied
    case restricted
}

public enum RemindersStoreError: LocalizedError, Sendable {
    case permissionDenied
    case reminderNotFound(String)
    case listNotFound(String)
    case noWritableSource
    case listNotModifiable

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "没有访问“提醒事项”的权限，请在系统设置中授权。"
        case .reminderNotFound:
            return "找不到对应的提醒事项，可能已被删除或同步移除。"
        case .listNotFound:
            return "找不到对应的提醒事项列表。"
        case .noWritableSource:
            return "当前没有可用于创建列表的提醒事项账户。"
        case .listNotModifiable:
            return "此列表为只读列表，无法修改或删除。"
        }
    }
}

public struct ReminderDraft: Sendable {
    public var title: String
    public var listID: String?
    public var notesBody: String
    public var checklist: [ChecklistItem]
    public var tags: [String]
    public var dueDate: Date?
    /// Minutes before start. -1 means end of a timed range. nil uses the system default.
    public var alertMinutes: [Int]? = nil
    public var hasDueTime: Bool
    public var startDate: Date?
    public var deadlineDate: Date?
    public var priority: TaskPriority
    public var recurrenceRule: RecurrenceRule?
    public var url: URL?
    public var isCompleted: Bool
    public var completionDate: Date?
    public var parentReminderID: String?

    public var recurrence: RecurrenceFrequency {
        get { recurrenceRule?.frequency ?? .none }
        set {
            if newValue == .none {
                recurrenceRule = nil
            } else if recurrenceRule?.frequency != newValue {
                recurrenceRule = RecurrenceRule(frequency: newValue)
            }
        }
    }

    public init(
        title: String,
        listID: String? = nil,
        notesBody: String = "",
        checklist: [ChecklistItem] = [],
        tags: [String] = [],
        dueDate: Date? = nil,
        hasDueTime: Bool = false,
        startDate: Date? = nil,
        deadlineDate: Date? = nil,
        priority: TaskPriority = .none,
        recurrence: RecurrenceFrequency = .none,
        recurrenceRule: RecurrenceRule? = nil,
        url: URL? = nil,
        isCompleted: Bool = false,
        completionDate: Date? = nil,
        parentReminderID: String? = nil
    ) {
        self.title = title
        self.listID = listID
        self.notesBody = notesBody
        self.checklist = checklist
        self.tags = tags
        self.dueDate = dueDate
        self.hasDueTime = hasDueTime
        self.startDate = startDate
        self.deadlineDate = deadlineDate
        self.priority = priority
        self.recurrenceRule = recurrenceRule.flatMap { $0.isEffectivelyNone ? nil : $0 }
            ?? (recurrence == .none ? nil : RecurrenceRule(frequency: recurrence))
        self.url = url
        self.isCompleted = isCompleted
        self.completionDate = completionDate
        let trimmedParent = parentReminderID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.parentReminderID = (trimmedParent?.isEmpty == false) ? trimmedParent : nil
    }
}

public protocol RemindersStoreProtocol: AnyObject {
    func authorizationState() -> RemindersAuthState
    func requestAccess() async throws -> Bool
    func fetchLists() async -> [ReminderList]
    func fetchAllReminders() async throws -> [ReminderItem]
    func createReminder(_ draft: ReminderDraft) async throws -> ReminderItem
    func updateReminder(_ item: ReminderItem) async throws -> ReminderItem
    func addSnooze(id: String, date: Date) async throws
    func deleteReminder(id: String) async throws
    func setTrashed(_ entry: TrashEntry, trashed: Bool) async throws -> ReminderItem
    func deleteTrashedReminder(_ entry: TrashEntry) async throws
    func createList(title: String, colorHex: String) async throws -> ReminderList
    func renameList(id: String, title: String, colorHex: String) async throws
    func deleteList(id: String) async throws
    func relocateListToBottom(id: String, newTitle: String, colorHex: String) async throws -> ReminderList
    @discardableResult
    func startObservingChanges(_ onChange: @escaping @Sendable () -> Void) -> UUID
    func stopObservingChanges(_ token: UUID)

    func calendarAuthorizationState() -> CalendarAuthState
    func requestCalendarAccess() async throws -> Bool
    func fetchSystemCalendars() async -> [SystemCalendarInfo]
    func fetchCalendarEvents(from startDate: Date, to endDate: Date) async throws -> [CalendarEventItem]
}

public extension RemindersStoreProtocol {
    func addSnooze(id: String, date: Date) async throws { throw RemindersStoreError.listNotModifiable }

    func setTrashed(_ entry: TrashEntry, trashed: Bool) async throws -> ReminderItem {
        try await updateReminder(trashed ? entry.record() : entry.item)
    }

    func deleteTrashedReminder(_ entry: TrashEntry) async throws {
        try await deleteReminder(id: entry.id)
    }

    func stopObservingChanges(_ token: UUID) {}
    func relocateListToBottom(id: String, newTitle: String, colorHex: String) async throws -> ReminderList {
        try await renameList(id: id, title: newTitle, colorHex: colorHex)
        let all = await fetchLists()
        guard let updated = all.first(where: { $0.id == id }) else {
            throw RemindersStoreError.listNotFound(id)
        }
        return updated
    }
    func calendarAuthorizationState() -> CalendarAuthState { .notDetermined }
    func requestCalendarAccess() async throws -> Bool { false }
    func fetchSystemCalendars() async -> [SystemCalendarInfo] { [] }
    func fetchCalendarEvents(from startDate: Date, to endDate: Date) async throws -> [CalendarEventItem] { [] }
}
