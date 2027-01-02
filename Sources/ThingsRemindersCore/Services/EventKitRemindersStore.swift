import AppKit
@preconcurrency import EventKit
import Foundation

public final class EventKitRemindersStore: RemindersStoreProtocol {
    private let store = EKEventStore()
    private let observerLock = NSLock()
    private let coalesceQueue = DispatchQueue(label: "ThingsReminders.StoreObserverCoalescer")
    private let calendarFetchQueue = DispatchQueue(label: "ThingsReminders.CalendarEventFetch", qos: .userInitiated)
    private var observers: [UUID: @Sendable () -> Void] = [:]
    private var changeObserver: NSObjectProtocol?
    private var pendingNotifyWorkItem: DispatchWorkItem?

    public init() {}

    deinit {
        observerLock.lock()
        pendingNotifyWorkItem?.cancel()
        pendingNotifyWorkItem = nil
        let observer = changeObserver
        changeObserver = nil
        observers.removeAll()
        observerLock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func authorizationState() -> RemindersAuthState {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        switch status {
        case .fullAccess:
            return .fullAccess
        case .authorized:
            return .fullAccess
        case .notDetermined:
            return .notDetermined
        case .denied, .writeOnly:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }

    public func requestAccess() async throws -> Bool {
        try await store.requestFullAccessToReminders()
    }

    public func calendarAuthorizationState() -> CalendarAuthState {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            return .fullAccess
        case .authorized:
            return .fullAccess
        case .notDetermined:
            return .notDetermined
        case .denied, .writeOnly:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }

    public func requestCalendarAccess() async throws -> Bool {
        try await store.requestFullAccessToEvents()
    }

    public func fetchSystemCalendars() async -> [SystemCalendarInfo] {
        guard calendarAuthorizationState() == .fullAccess else { return [] }
        return store.calendars(for: .event)
            .map { cal in
                SystemCalendarInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    sourceTitle: cal.source?.title ?? "",
                    colorHex: Self.hexString(from: cal.cgColor) ?? "#5856D6"
                )
            }
            .sorted { lhs, rhs in
                if lhs.sourceTitle != rhs.sourceTitle {
                    return lhs.sourceTitle.localizedStandardCompare(rhs.sourceTitle) == .orderedAscending
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    public func fetchCalendarEvents(from startDate: Date, to endDate: Date) async throws -> [CalendarEventItem] {
        guard calendarAuthorizationState() == .fullAccess, endDate > startDate else {
            return []
        }
        nonisolated(unsafe) let eventStore = store
        return await withCheckedContinuation { continuation in
            calendarFetchQueue.async {
                let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: nil)
                let ekEvents = eventStore.events(matching: predicate)
                let items = ekEvents
                    .filter { $0.status != .canceled }
                    .compactMap { event -> CalendarEventItem? in
                        guard let start = event.startDate, let end = event.endDate else { return nil }
                        let identifier = event.eventIdentifier ?? UUID().uuidString
                        let cal = event.calendar
                        return CalendarEventItem(
                            eventIdentifier: identifier,
                            calendarID: cal?.calendarIdentifier ?? "",
                            calendarTitle: cal?.title ?? "日历",
                            calendarColorHex: Self.hexString(from: cal?.cgColor) ?? "#5856D6",
                            title: event.title ?? "无标题日程",
                            startDate: start,
                            endDate: end,
                            isAllDay: event.isAllDay,
                            location: event.location,
                            notes: event.notes,
                            url: event.url
                        )
                    }
                    .sorted { lhs, rhs in
                        if lhs.isAllDay != rhs.isAllDay {
                            return lhs.isAllDay
                        }
                        if lhs.startDate != rhs.startDate {
                            return lhs.startDate < rhs.startDate
                        }
                        if lhs.endDate != rhs.endDate {
                            return lhs.endDate < rhs.endDate
                        }
                        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                    }
                continuation.resume(returning: items)
            }
        }
    }

    public func fetchLists() async -> [ReminderList] {
        guard authorizationState() == .fullAccess else { return [] }
        let defaultID = store.defaultCalendarForNewReminders()?.calendarIdentifier
        let calendars = store.calendars(for: .reminder)
        return calendars.map { calendar in
            Self.convertCalendar(calendar, isDefault: calendar.calendarIdentifier == defaultID)
        }
        .sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault {
                return lhs.isDefault
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    public func fetchAllReminders() async throws -> [ReminderItem] {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        let predicate = store.predicateForReminders(in: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { ekReminders in
                let items = (ekReminders ?? []).map(Self.convertReminder)
                continuation.resume(returning: items)
            }
        }
    }

    public func createReminder(_ draft: ReminderDraft) async throws -> ReminderItem {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }

        let ekReminder = EKReminder(eventStore: store)
        let targetCalendar: EKCalendar
        if let listID = draft.listID {
            guard let target = store.calendar(withIdentifier: listID) else {
                throw RemindersStoreError.listNotFound(listID)
            }
            targetCalendar = target
        } else if let defaultCal = store.defaultCalendarForNewReminders() {
            targetCalendar = defaultCal
        } else if let first = store.calendars(for: .reminder).first {
            targetCalendar = first
        } else {
            throw RemindersStoreError.listNotFound("default")
        }
        guard targetCalendar.allowsContentModifications else {
            throw RemindersStoreError.listNotModifiable
        }
        ekReminder.calendar = targetCalendar

        ekReminder.title = draft.title
        ekReminder.notes = NotesCodec.encode(
            body: draft.notesBody,
            checklist: draft.checklist,
            tags: draft.tags,
            deadlineDate: draft.deadlineDate,
            parentReminderID: draft.parentReminderID
        )
        ekReminder.priority = draft.priority.rawValue
        ekReminder.url = draft.url
        let defaults = UserDefaults.standard
        let advance = defaults.integer(forKey: "entryAlert")
        let defaultAlerts: [Int] = advance < 0 ? [] : [advance]
        Self.applySchedule(
            to: ekReminder,
            dueDate: draft.dueDate,
            hasDueTime: draft.hasDueTime,
            startDate: draft.startDate,
            recurrence: draft.recurrence,
            recurrenceRule: draft.recurrenceRule,
            previousDueDate: nil,
            previousHasDueTime: false,
            alertMinutes: draft.alertMinutes ?? defaultAlerts
        )
        if !draft.hasDueTime, let day = draft.dueDate,
           let hour = defaults.object(forKey: "entryAllDayHour") as? Int, (0...23).contains(hour),
           let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) {
            ekReminder.addAlarm(EKAlarm(absoluteDate: date))
        }

        if draft.isCompleted {
            ekReminder.isCompleted = true
            ekReminder.completionDate = draft.completionDate ?? Date()
        }

        try store.save(ekReminder, commit: true)
        scheduleCoalescedNotify()
        return Self.convertReminder(ekReminder)
    }

    public func addSnooze(id: String, date: Date) async throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, !reminder.isCompleted else {
            throw RemindersStoreError.reminderNotFound(id)
        }
        guard reminder.calendar.allowsContentModifications else { throw RemindersStoreError.listNotModifiable }
        reminder.addAlarm(EKAlarm(absoluteDate: date))
        try store.save(reminder, commit: true)
        scheduleCoalescedNotify()
    }

    public func updateReminder(_ item: ReminderItem) async throws -> ReminderItem {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        guard let ekReminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else {
            throw RemindersStoreError.reminderNotFound(item.id)
        }

        if let currentCalendar = ekReminder.calendar, !currentCalendar.allowsContentModifications {
            throw RemindersStoreError.listNotModifiable
        }

        // An editor in another window must not overwrite a pending deletion.
        if TrashEntry(record: Self.convertReminder(ekReminder)) != nil {
            throw RemindersStoreError.reminderNotFound(item.id)
        }

        if ekReminder.calendar?.calendarIdentifier != item.listID,
           let targetCalendar = store.calendar(withIdentifier: item.listID) {
            guard targetCalendar.allowsContentModifications else {
                throw RemindersStoreError.listNotModifiable
            }
            ekReminder.calendar = targetCalendar
        }

        let previousDue = Self.extractDueDate(from: ekReminder)
        let wasCompleted = ekReminder.isCompleted
        let hadRecurrence = !(ekReminder.recurrenceRules?.isEmpty ?? true)
        let previousRule = Self.convertRecurrenceRule(from: ekReminder.recurrenceRules?.first)

        ekReminder.title = item.title
        ekReminder.notes = item.encodedNotes
        ekReminder.priority = item.priority.rawValue
        ekReminder.url = item.url

        if ekReminder.isCompleted != item.isCompleted {
            ekReminder.isCompleted = item.isCompleted
            ekReminder.completionDate = item.isCompleted ? (item.completionDate ?? Date()) : nil
        } else if ekReminder.isCompleted && item.completionDate != ekReminder.completionDate {
            ekReminder.completionDate = item.completionDate
        }

        // Preserve EventKit's native repeating-occurrence generation when merely completing a repeating reminder.
        let isPureRepeatingCompletion = !wasCompleted
            && item.isCompleted
            && hadRecurrence
            && item.recurrenceRule == previousRule
            && item.dueDate == previousDue.dueDate
            && item.hasDueTime == previousDue.hasDueTime

        if !isPureRepeatingCompletion {
            Self.applySchedule(
                to: ekReminder,
                dueDate: item.dueDate,
                hasDueTime: item.hasDueTime,
                startDate: item.startDate,
                recurrence: item.recurrence,
                recurrenceRule: item.recurrenceRule,
                previousDueDate: previousDue.dueDate,
                previousHasDueTime: previousDue.hasDueTime,
                alertMinutes: item.alertMinutes
            )
        }

        try store.save(ekReminder, commit: true)
        scheduleCoalescedNotify()
        return Self.convertReminder(ekReminder)
    }

    private func writableReminder(_ entry: TrashEntry, currentlyTrashed: Bool) throws -> EKReminder {
        guard authorizationState() == .fullAccess else { throw RemindersStoreError.permissionDenied }
        guard let reminder = store.calendarItem(withIdentifier: entry.id) as? EKReminder,
              TrashEntry(record: Self.convertReminder(reminder))?.token == (currentlyTrashed ? entry.token : nil)
        else { throw RemindersStoreError.reminderNotFound(entry.id) }
        guard reminder.calendar?.allowsContentModifications == true else { throw RemindersStoreError.listNotModifiable }
        return reminder
    }

    public func setTrashed(_ entry: TrashEntry, trashed: Bool) async throws -> ReminderItem {
        let reminder = try writableReminder(entry, currentlyTrashed: !trashed)
        // Preserve raw notes, dates and custom alarms. Clear recurrence before
        // completion so this operation does not generate the next occurrence.
        if trashed {
            reminder.notes = try entry.markedNotes(reminder.notes)
            reminder.recurrenceRules = nil
            reminder.isCompleted = true
            reminder.completionDate = entry.deletedAt
        } else {
            let notes = reminder.notes ?? ""
            reminder.notes = notes.firstIndex(where: \.isNewline).map { String(notes[notes.index(after: $0)...]) }
            reminder.isCompleted = entry.item.isCompleted
            reminder.completionDate = entry.item.completionDate
            if let recurrence = entry.item.recurrenceRule, let rule = Self.ekRecurrenceRule(from: recurrence) {
                reminder.addRecurrenceRule(rule)
            }
        }
        try store.save(reminder, commit: true)
        scheduleCoalescedNotify()
        return Self.convertReminder(reminder)
    }

    public func deleteTrashedReminder(_ entry: TrashEntry) async throws {
        let reminder = try writableReminder(entry, currentlyTrashed: true)
        try store.remove(reminder, commit: true)
        scheduleCoalescedNotify()
    }

    public func deleteReminder(id: String) async throws {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        guard let ekReminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw RemindersStoreError.reminderNotFound(id)
        }
        if let currentCalendar = ekReminder.calendar, !currentCalendar.allowsContentModifications {
            throw RemindersStoreError.listNotModifiable
        }
        try store.remove(ekReminder, commit: true)
        scheduleCoalescedNotify()
    }

    public func createList(title: String, colorHex: String) async throws -> ReminderList {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        let source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local })
            ?? store.sources.first
        guard let source else {
            throw RemindersStoreError.noWritableSource
        }

        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = title
        calendar.source = source
        if let cgColor = Self.cgColor(from: colorHex) {
            calendar.cgColor = cgColor
        }

        try store.saveCalendar(calendar, commit: true)
        scheduleCoalescedNotify()
        let defaultID = store.defaultCalendarForNewReminders()?.calendarIdentifier
        return Self.convertCalendar(calendar, isDefault: calendar.calendarIdentifier == defaultID)
    }

    public func renameList(id: String, title: String, colorHex: String) async throws {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        guard let calendar = store.calendar(withIdentifier: id) else {
            throw RemindersStoreError.listNotFound(id)
        }
        guard calendar.allowsContentModifications else {
            throw RemindersStoreError.listNotModifiable
        }
        calendar.title = title
        if let cgColor = Self.cgColor(from: colorHex) {
            calendar.cgColor = cgColor
        }
        try store.saveCalendar(calendar, commit: true)
        scheduleCoalescedNotify()
    }

    public func deleteList(id: String) async throws {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        guard let calendar = store.calendar(withIdentifier: id) else {
            throw RemindersStoreError.listNotFound(id)
        }
        guard calendar.allowsContentModifications else {
            throw RemindersStoreError.listNotModifiable
        }
        try store.removeCalendar(calendar, commit: true)
        scheduleCoalescedNotify()
    }

    /// Recreates the calendar at the bottom of the native Apple Reminders sidebar,
    /// losslessly moving every `EKReminder` (open & completed) before removing the old calendar.
    public func relocateListToBottom(id: String, newTitle: String, colorHex: String) async throws -> ReminderList {
        guard authorizationState() == .fullAccess else {
            throw RemindersStoreError.permissionDenied
        }
        guard let oldCalendar = store.calendar(withIdentifier: id) else {
            throw RemindersStoreError.listNotFound(id)
        }
        guard oldCalendar.allowsContentModifications else {
            throw RemindersStoreError.listNotModifiable
        }

        // Never delete the system default list; fall back to in-place rename.
        if oldCalendar.calendarIdentifier == store.defaultCalendarForNewReminders()?.calendarIdentifier {
            try await renameList(id: id, title: newTitle, colorHex: colorHex)
            return Self.convertCalendar(oldCalendar, isDefault: true)
        }

        let source = oldCalendar.source
            ?? store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local })
            ?? store.sources.first
        guard let source else {
            throw RemindersStoreError.noWritableSource
        }

        let newCalendar = EKCalendar(for: .reminder, eventStore: store)
        newCalendar.title = newTitle
        newCalendar.source = source
        if let cgColor = Self.cgColor(from: colorHex) {
            newCalendar.cgColor = cgColor
        } else {
            newCalendar.cgColor = oldCalendar.cgColor
        }
        try store.saveCalendar(newCalendar, commit: true)

        let predicate = store.predicateForReminders(in: [oldCalendar])
        let existingReminders: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { ekReminders in
                continuation.resume(returning: ekReminders ?? [])
            }
        }

        do {
            for ekReminder in existingReminders {
                ekReminder.calendar = newCalendar
                try store.save(ekReminder, commit: false)
            }
            if !existingReminders.isEmpty {
                try store.commit()
            }
            try store.removeCalendar(oldCalendar, commit: true)
            scheduleCoalescedNotify()
            return Self.convertCalendar(newCalendar, isDefault: false)
        } catch {
            store.reset()
            if let created = store.calendar(withIdentifier: newCalendar.calendarIdentifier) {
                try? store.removeCalendar(created, commit: true)
            }
            throw error
        }
    }

    @discardableResult
    public func startObservingChanges(_ onChange: @escaping @Sendable () -> Void) -> UUID {
        let token = UUID()
        observerLock.lock()
        observers[token] = onChange
        let shouldInstall = (changeObserver == nil)
        observerLock.unlock()

        if shouldInstall {
            let observer = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: store,
                queue: nil
            ) { [weak self] _ in
                self?.scheduleCoalescedNotify()
            }
            observerLock.lock()
            if changeObserver == nil {
                changeObserver = observer
            } else {
                NotificationCenter.default.removeObserver(observer)
            }
            observerLock.unlock()
        }
        return token
    }

    public func stopObservingChanges(_ token: UUID) {
        observerLock.lock()
        observers.removeValue(forKey: token)
        var observerToRemove: NSObjectProtocol?
        if observers.isEmpty {
            observerToRemove = changeObserver
            changeObserver = nil
            pendingNotifyWorkItem?.cancel()
            pendingNotifyWorkItem = nil
        }
        observerLock.unlock()

        if let observerToRemove {
            NotificationCenter.default.removeObserver(observerToRemove)
        }
    }

    private func scheduleCoalescedNotify() {
        observerLock.lock()
        guard !observers.isEmpty else {
            observerLock.unlock()
            return
        }
        pendingNotifyWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.notifyObservers()
        }
        pendingNotifyWorkItem = workItem
        observerLock.unlock()

        coalesceQueue.asyncAfter(deadline: .now() + .milliseconds(120), execute: workItem)
    }

    private func notifyObservers() {
        observerLock.lock()
        pendingNotifyWorkItem = nil
        let snapshot = Array(observers.values)
        observerLock.unlock()
        for callback in snapshot {
            callback()
        }
    }

    // MARK: - Conversion Helpers

    private static func gregorianCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        return cal
    }

    private static func dateFromComponents(_ comps: DateComponents) -> Date? {
        var resolvedCalendar = comps.calendar ?? gregorianCalendar()
        resolvedCalendar.timeZone = comps.timeZone ?? TimeZone.current
        return resolvedCalendar.date(from: comps)
    }

    private static func extractDueDate(from reminder: EKReminder) -> (dueDate: Date?, hasDueTime: Bool) {
        guard let comps = reminder.dueDateComponents else {
            return (nil, false)
        }
        let hasDueTime = (comps.hour != nil && comps.minute != nil)
        return (dateFromComponents(comps), hasDueTime)
    }

    private static func convertCalendar(_ calendar: EKCalendar, isDefault: Bool) -> ReminderList {
        ReminderList(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            sourceTitle: calendar.source?.title ?? "",
            colorHex: hexString(from: calendar.cgColor) ?? "#509CFF",
            isDefault: isDefault,
            allowsContentModifications: calendar.allowsContentModifications
        )
    }

    private static func convertReminder(_ reminder: EKReminder) -> ReminderItem {
        let parsedNotes = NotesCodec.parse(reminder.notes)
        let dueInfo = extractDueDate(from: reminder)

        var startDate: Date?
        if let startComps = reminder.startDateComponents {
            startDate = dateFromComponents(startComps)
        }

        let recurrenceRule = convertRecurrenceRule(from: reminder.recurrenceRules?.first)

        var item = ReminderItem(
            id: reminder.calendarItemIdentifier,
            externalID: reminder.calendarItemExternalIdentifier ?? reminder.calendarItemIdentifier,
            parentReminderID: parsedNotes.parentReminderID,
            listID: reminder.calendar?.calendarIdentifier ?? "",
            title: reminder.title ?? "",
            notesBody: parsedNotes.body,
            checklist: parsedNotes.checklist,
            tags: parsedNotes.tags,
            dueDate: dueInfo.dueDate,
            hasDueTime: dueInfo.hasDueTime,
            startDate: startDate,
            deadlineDate: parsedNotes.deadlineDate,
            isCompleted: reminder.isCompleted,
            completionDate: reminder.completionDate,
            creationDate: reminder.creationDate,
            priority: TaskPriority.fromEventKit(reminder.priority),
            recurrenceRule: recurrenceRule,
            url: reminder.url
        )
        if dueInfo.hasDueTime, let due = dueInfo.dueDate {
            item.alertMinutes = reminder.alarms?.compactMap {
                alertOffset($0, due: due, start: startDate)
            }.sorted() ?? []
        }
        return item
    }

    private static func alertOffset(_ alarm: EKAlarm, due: Date, start: Date?) -> Int? {
        guard alarm.structuredLocation == nil, let date = alarm.absoluteDate else { return nil }
        let anchor = min(start ?? due, due)
        if anchor < due && abs(date.timeIntervalSince(due)) < 1 { return -1 }
        let minutes = anchor.timeIntervalSince(date) / 60
        guard (0...10080).contains(minutes), abs(minutes.rounded() - minutes) < 0.001 else { return nil }
        return Int(minutes.rounded())
    }

    internal static func applySchedule(
        to reminder: EKReminder,
        dueDate: Date?,
        hasDueTime: Bool,
        startDate: Date?,
        recurrence: RecurrenceFrequency,
        recurrenceRule: RecurrenceRule? = nil,
        previousDueDate: Date? = nil,
        previousHasDueTime: Bool = false,
        alertMinutes: [Int]? = nil
    ) {
        let greg = gregorianCalendar()
        let requestedRule = recurrenceRule.flatMap { $0.isEffectivelyNone ? nil : $0 }
            ?? (recurrence == .none ? nil : RecurrenceRule(frequency: recurrence, calendar: greg))
        let effectiveRule: RecurrenceRule? = (dueDate != nil) ? requestedRule : nil

        let previousStart = reminder.startDateComponents.flatMap { dateFromComponents($0) }
        let existingAlerts = reminder.alarms?.compactMap { alarm in
            previousDueDate.flatMap { alertOffset(alarm, due: $0, start: previousStart) }
        }.sorted() ?? []
        let updateAlerts = previousDueDate != dueDate || previousHasDueTime != hasDueTime
            || (previousStart ?? previousDueDate) != (startDate ?? dueDate)
            || (alertMinutes != nil && existingAlerts != alertMinutes?.sorted())
        if !previousHasDueTime, let oldDay = previousDueDate,
           let hour = UserDefaults.standard.object(forKey: "entryAllDayHour") as? Int, (0...23).contains(hour),
           let oldDate = greg.date(bySettingHour: hour, minute: 0, second: 0, of: oldDay), updateAlerts {
            let oldAlarms = (reminder.alarms ?? []).filter {
                $0.structuredLocation == nil && $0.absoluteDate == oldDate
            }
            if !oldAlarms.isEmpty {
                for alarm in oldAlarms { reminder.removeAlarm(alarm) }
                if !hasDueTime, let dueDate, let newDate = greg.date(bySettingHour: hour, minute: 0, second: 0, of: dueDate) {
                    reminder.addAlarm(EKAlarm(absoluteDate: newDate))
                }
            }
        }
        if updateAlerts, previousHasDueTime, let oldDue = previousDueDate,
           alertMinutes != nil {
            for alarm in reminder.alarms ?? [] where alertOffset(alarm, due: oldDue, start: previousStart) != nil {
                reminder.removeAlarm(alarm)
            }
        }

        func matchesAbsoluteAlarm(_ alarm: EKAlarm, date: Date?) -> Bool {
            guard let date,
                  alarm.structuredLocation == nil,
                  let alarmDate = alarm.absoluteDate else {
                return false
            }
            return abs(alarmDate.timeIntervalSince(date)) < 60
        }

        if let dueDate {
            if hasDueTime {
                var comps = greg.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
                comps.calendar = greg
                comps.timeZone = TimeZone.current
                reminder.dueDateComponents = comps

                let anchor = min(startDate ?? dueDate, dueDate)
                let targets = Set((alertMinutes ?? [0]).map { minutes in
                    minutes < 0 ? dueDate : anchor.addingTimeInterval(-60 * Double(minutes))
                })
                for date in targets.sorted() where updateAlerts {
                    if !(reminder.alarms ?? []).contains(where: { matchesAbsoluteAlarm($0, date: date) }) {
                        reminder.addAlarm(EKAlarm(absoluteDate: date))
                    }
                }
                if alertMinutes == nil && previousHasDueTime && !targets.contains(previousDueDate ?? dueDate) {
                    for alarm in reminder.alarms ?? [] where matchesAbsoluteAlarm(alarm, date: previousDueDate) {
                        reminder.removeAlarm(alarm)
                    }
                }
            } else {
                var comps = greg.dateComponents([.year, .month, .day], from: dueDate)
                comps.calendar = greg
                comps.timeZone = nil
                reminder.dueDateComponents = comps

                if previousHasDueTime {
                    for alarm in reminder.alarms ?? [] where matchesAbsoluteAlarm(alarm, date: previousDueDate) {
                        reminder.removeAlarm(alarm)
                    }
                }
            }
        } else {
            reminder.dueDateComponents = nil
            if previousHasDueTime {
                for alarm in reminder.alarms ?? [] where matchesAbsoluteAlarm(alarm, date: previousDueDate) {
                    reminder.removeAlarm(alarm)
                }
            }
        }

        if let startDate {
            var startComps = greg.dateComponents([.year, .month, .day], from: startDate)
            startComps.calendar = greg
            if dueDate != nil, hasDueTime {
                let time = greg.dateComponents([.hour, .minute], from: startDate)
                startComps.hour = time.hour
                startComps.minute = time.minute
                startComps.timeZone = TimeZone.current
            } else if dueDate == nil, let existing = reminder.startDateComponents,
                      existing.hour != nil || existing.minute != nil {
                startComps.hour = existing.hour
                startComps.minute = existing.minute
                startComps.second = existing.second
                startComps.timeZone = existing.timeZone
            } else {
                startComps.timeZone = nil
            }
            reminder.startDateComponents = startComps
        } else if effectiveRule != nil, let dueComps = reminder.dueDateComponents {
            // EventKit/iCloud repeating reminders expect startDateComponents aligned with dueDateComponents.
            reminder.startDateComponents = dueComps
        } else {
            reminder.startDateComponents = nil
        }

        let currentRule = convertRecurrenceRule(from: reminder.recurrenceRules?.first)
        if effectiveRule != currentRule {
            for existing in reminder.recurrenceRules ?? [] {
                reminder.removeRecurrenceRule(existing)
            }
            if let target = effectiveRule, let ekRule = ekRecurrenceRule(from: target) {
                reminder.addRecurrenceRule(ekRule)
            } else {
                reminder.recurrenceRules = nil
            }
        }
    }

    internal static func convertRecurrenceRule(from rule: EKRecurrenceRule?) -> RecurrenceRule? {
        guard let rule else { return nil }
        let frequency = convertRecurrence(from: rule)
        guard frequency != .none else { return nil }

        let interval = max(1, rule.interval)
        let weekdays: [RecurrenceWeekday]
        if frequency == .weekly, let days = rule.daysOfTheWeek {
            weekdays = days.compactMap { day in
                guard day.weekNumber == 0 else { return nil }
                return RecurrenceWeekday(rawValue: day.dayOfTheWeek.rawValue)
            }
        } else {
            weekdays = []
        }

        let end: RecurrenceEnd
        if let recEnd = rule.recurrenceEnd {
            if let endDate = recEnd.endDate {
                end = .onDate(gregorianCalendar().startOfDay(for: endDate))
            } else if recEnd.occurrenceCount > 0 {
                end = .afterCount(recEnd.occurrenceCount)
            } else {
                end = .never
            }
        } else {
            end = .never
        }

        return RecurrenceRule(
            frequency: frequency,
            interval: interval,
            weekdays: weekdays,
            end: end,
            calendar: gregorianCalendar()
        )
    }

    internal static func ekRecurrenceRule(from rule: RecurrenceRule) -> EKRecurrenceRule? {
        guard let ekFreq = ekRecurrenceFrequency(from: rule.frequency) else { return nil }
        let greg = gregorianCalendar()

        let ekDays: [EKRecurrenceDayOfWeek]?
        if rule.frequency == .weekly && !rule.weekdays.isEmpty {
            let mapped = rule.weekdays.compactMap { weekday -> EKRecurrenceDayOfWeek? in
                guard let ekWeekday = EKWeekday(rawValue: weekday.rawValue) else { return nil }
                return EKRecurrenceDayOfWeek(ekWeekday)
            }
            ekDays = mapped.isEmpty ? nil : mapped
        } else {
            ekDays = nil
        }

        let ekEnd: EKRecurrenceEnd?
        switch rule.end {
        case .never:
            ekEnd = nil
        case .onDate(let day):
            let startOfDay = greg.startOfDay(for: day)
            let endOfDay = greg.date(bySettingHour: 23, minute: 59, second: 59, of: startOfDay) ?? startOfDay
            ekEnd = EKRecurrenceEnd(end: endOfDay)
        case .afterCount(let count):
            ekEnd = EKRecurrenceEnd(occurrenceCount: max(1, count))
        }

        return EKRecurrenceRule(
            recurrenceWith: ekFreq,
            interval: max(1, rule.interval),
            daysOfTheWeek: ekDays,
            daysOfTheMonth: nil,
            monthsOfTheYear: nil,
            weeksOfTheYear: nil,
            daysOfTheYear: nil,
            setPositions: nil,
            end: ekEnd
        )
    }

    internal static func convertRecurrence(from rule: EKRecurrenceRule?) -> RecurrenceFrequency {
        guard let rule else { return .none }
        switch rule.frequency {
        case .daily: return .daily
        case .weekly: return .weekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        @unknown default: return .none
        }
    }

    internal static func ekRecurrenceFrequency(from frequency: RecurrenceFrequency) -> EKRecurrenceFrequency? {
        switch frequency {
        case .none: return nil
        case .daily: return .daily
        case .weekly: return .weekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        }
    }

    internal static func hexString(from cgColor: CGColor?) -> String? {
        guard let cgColor,
              let nsColor = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else {
            return nil
        }
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    internal static func cgColor(from hex: String) -> CGColor? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
    }
}
