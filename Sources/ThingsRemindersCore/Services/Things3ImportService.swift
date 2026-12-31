import AppKit
import Foundation

public enum Things3TodoStatus: String, Codable, Sendable {
    case open
    case completed
    case canceled
}

public struct Things3Area: Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct Things3Project: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let notes: String
    public let status: Things3TodoStatus
    public let areaID: String?
    public let areaName: String?
    public let tagNames: [String]
    public let dueDate: Date?
    public let activationDate: Date?
    public let completionDate: Date?

    public init(
        id: String,
        name: String,
        notes: String = "",
        status: Things3TodoStatus = .open,
        areaID: String? = nil,
        areaName: String? = nil,
        tagNames: [String] = [],
        dueDate: Date? = nil,
        activationDate: Date? = nil,
        completionDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.status = status
        self.areaID = areaID
        self.areaName = areaName
        self.tagNames = tagNames
        self.dueDate = dueDate
        self.activationDate = activationDate
        self.completionDate = completionDate
    }
}

public struct Things3Todo: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let notes: String
    public let status: Things3TodoStatus
    public let areaID: String?
    public let areaName: String?
    public let projectID: String?
    public let projectName: String?
    public let tagNames: [String]
    public let dueDate: Date?
    public let activationDate: Date?
    public let completionDate: Date?
    public let isInInbox: Bool
    public let isInToday: Bool
    public let isInUpcoming: Bool
    public let isInAnytime: Bool
    public let isInSomeday: Bool

    public init(
        id: String,
        name: String,
        notes: String = "",
        status: Things3TodoStatus = .open,
        areaID: String? = nil,
        areaName: String? = nil,
        projectID: String? = nil,
        projectName: String? = nil,
        tagNames: [String] = [],
        dueDate: Date? = nil,
        activationDate: Date? = nil,
        completionDate: Date? = nil,
        isInInbox: Bool = false,
        isInToday: Bool = false,
        isInUpcoming: Bool = false,
        isInAnytime: Bool = false,
        isInSomeday: Bool = false
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.status = status
        self.areaID = areaID
        self.areaName = areaName
        self.projectID = projectID
        self.projectName = projectName
        self.tagNames = tagNames
        self.dueDate = dueDate
        self.activationDate = activationDate
        self.completionDate = completionDate
        self.isInInbox = isInInbox
        self.isInToday = isInToday
        self.isInUpcoming = isInUpcoming
        self.isInAnytime = isInAnytime
        self.isInSomeday = isInSomeday
    }
}

public struct Things3Snapshot: Codable, Equatable, Sendable {
    public let areas: [Things3Area]
    public let projects: [Things3Project]
    public let todos: [Things3Todo]

    public var openTodoCount: Int {
        todos.filter { $0.status == .open }.count
    }

    public var completedTodoCount: Int {
        todos.filter { $0.status == .completed }.count
    }

    public var canceledTodoCount: Int {
        todos.filter { $0.status == .canceled }.count
    }

    public init(
        areas: [Things3Area],
        projects: [Things3Project],
        todos: [Things3Todo]
    ) {
        self.areas = areas
        self.projects = projects
        self.todos = todos
    }
}

public struct Things3ImportOptions: Equatable, Sendable {
    public var includeCompleted: Bool
    public var skipDuplicates: Bool
    public var standaloneProjectAreaName: String

    public init(
        includeCompleted: Bool = false,
        skipDuplicates: Bool = true,
        standaloneProjectAreaName: String = "独立项目"
    ) {
        self.includeCompleted = includeCompleted
        self.skipDuplicates = skipDuplicates
        self.standaloneProjectAreaName = standaloneProjectAreaName
    }
}

public struct Things3ImportProgress: Sendable {
    public let processed: Int
    public let total: Int
    public let currentTitle: String

    public init(processed: Int, total: Int, currentTitle: String) {
        self.processed = processed
        self.total = total
        self.currentTitle = currentTitle
    }
}

public struct Things3ImportReport: Equatable, Sendable {
    public var createdLists: Int
    public var createdTasks: Int
    public var skippedDuplicates: Int
    public var failedTasks: Int
    public var errors: [String]

    public init(
        createdLists: Int = 0,
        createdTasks: Int = 0,
        skippedDuplicates: Int = 0,
        failedTasks: Int = 0,
        errors: [String] = []
    ) {
        self.createdLists = createdLists
        self.createdTasks = createdTasks
        self.skippedDuplicates = skippedDuplicates
        self.failedTasks = failedTasks
        self.errors = errors
    }
}

public enum Things3ImportError: LocalizedError, Equatable, Sendable {
    case thingsNotInstalled
    case automationPermissionDenied
    case automationTimedOut
    case scriptExecutionFailed(String)
    case invalidPayload(String)
    case remindersPermissionDenied

    public var errorDescription: String? {
        switch self {
        case .thingsNotInstalled:
            return "未检测到 Things 3 应用，请确认已安装 Things 3。"
        case .automationPermissionDenied:
            return "没有控制 Things 3 的自动化权限。请在「系统设置 → 隐私与安全性 → 自动化」中允许 ThingsReminders 访问 Things3。"
        case .automationTimedOut:
            return "读取 Things 3 超时。如果系统弹出了自动化授权框，请先点击“允许”后再重试；或前往「系统设置 → 隐私与安全性 → 自动化」检查权限。"
        case .scriptExecutionFailed(let message):
            return "读取 Things 3 失败：\(message)"
        case .invalidPayload(let message):
            return "解析 Things 3 数据失败：\(message)"
        case .remindersPermissionDenied:
            return "没有访问“提醒事项”的权限，请在系统设置中授权。"
        }
    }
}

public protocol Things3SourceProtocol: Sendable {
    func fetchSnapshot(includeCompleted: Bool) async throws -> Things3Snapshot
}

public final class Things3AppleScriptSource: Things3SourceProtocol {
    private static let bundleIdentifier = "com.culturedcode.ThingsMac"
    private static let defaultAppPath = "/Applications/Things3.app"
    private static let timeoutSeconds: TimeInterval = 30

    // Strictly uses documented public properties from Things.sdef (no private/hidden APIs or SQLite).
    public static let exportJXAScript = #"""
function run(argv) {
    var includeCompleted = (argv && argv.length > 0 && argv[0] === "1");
    var app = Application("Things3");
    app.includeStandardAdditions = false;

    function safeCall(fn, fallback) {
        try {
            var v = fn();
            return (v === undefined || v === null) ? fallback : v;
        } catch (e) {
            return fallback;
        }
    }

    function isoDate(d) {
        if (!d) return null;
        try {
            if (typeof d.toISOString === "function") {
                return d.toISOString();
            }
        } catch (e) {}
        return null;
    }

    function splitTags(raw) {
        if (!raw || typeof raw !== "string") return [];
        return raw.split(",").map(function(s) { return s.trim(); }).filter(function(s) { return s.length > 0; });
    }

    function normalizeStatus(raw) {
        var s = String(raw || "open").toLowerCase();
        if (s.indexOf("completed") >= 0) return "completed";
        if (s.indexOf("canceled") >= 0 || s.indexOf("cancelled") >= 0) return "canceled";
        return "open";
    }

    var areas = [];
    var rawAreas = safeCall(function() { return app.areas(); }, []);
    for (var i = 0; i < rawAreas.length; i++) {
        var a = rawAreas[i];
        var aId = String(safeCall(function() { return a.id(); }, ""));
        var aName = String(safeCall(function() { return a.name(); }, "")).trim();
        if (aId && aName) {
            areas.push({ id: aId, name: aName });
        }
    }

    var projects = [];
    var projectIDSet = {};
    var rawProjects = safeCall(function() { return app.projects(); }, []);
    for (var pIdx = 0; pIdx < rawProjects.length; pIdx++) {
        var p = rawProjects[pIdx];
        var pId = String(safeCall(function() { return p.id(); }, ""));
        if (!pId) continue;
        projectIDSet[pId] = true;

        var pStatus = normalizeStatus(safeCall(function() { return p.status(); }, "open"));
        if (!includeCompleted && pStatus !== "open") continue;

        var pArea = safeCall(function() { return p.area(); }, null);
        var pAreaID = pArea ? String(safeCall(function() { return pArea.id(); }, "")) : null;
        var pAreaName = pArea ? String(safeCall(function() { return pArea.name(); }, "")).trim() : null;

        projects.push({
            id: pId,
            name: String(safeCall(function() { return p.name(); }, "")).trim(),
            notes: String(safeCall(function() { return p.notes(); }, "")),
            status: pStatus,
            areaID: pAreaID || null,
            areaName: pAreaName || null,
            tagNames: splitTags(safeCall(function() { return p.tagNames(); }, "")),
            dueDate: isoDate(safeCall(function() { return p.dueDate(); }, null)),
            activationDate: isoDate(safeCall(function() { return p.activationDate(); }, null)),
            completionDate: isoDate(safeCall(function() { return p.completionDate(); }, null))
        });
    }

    function matchBuiltInKey(listID, listName) {
        var id = String(listID || "");
        var name = String(listName || "").trim().toLowerCase();
        if (id === "TMInboxListSource" || name === "inbox" || name === "收件箱") return "inbox";
        if (id === "TMTodayListSource" || name === "today" || name === "今天") return "today";
        if (id === "TMNextListSource" || name === "anytime" || name === "随时") return "anytime";
        if (id === "TMCalendarListSource" || name === "upcoming" || name === "计划" || name === "即将到来") return "upcoming";
        if (id === "TMSomedayListSource" || name === "someday" || name === "某天") return "someday";
        if (id === "TMLogbookListSource" || name === "logbook" || name === "日志簿") return "logbook";
        if (id === "TMTrashListSource" || name === "trash" || name === "废纸篓") return "trash";
        return null;
    }

    var builtInLists = {};
    var rawLists = safeCall(function() { return app.lists(); }, []);
    for (var lIdx = 0; lIdx < rawLists.length; lIdx++) {
        var l = rawLists[lIdx];
        var lId = String(safeCall(function() { return l.id(); }, ""));
        var lName = String(safeCall(function() { return l.name(); }, ""));
        var key = matchBuiltInKey(lId, lName);
        if (key && !builtInLists[key]) {
            builtInLists[key] = l;
        }
    }

    var bucketSets = {
        inbox: {},
        today: {},
        upcoming: {},
        anytime: {},
        someday: {},
        trash: {}
    };

    var seenTodoByID = {};
    var todos = [];

    function captureBucketIDs(key) {
        var listObj = builtInLists[key];
        if (!listObj) return [];
        var listTodos = safeCall(function() { return listObj.toDos(); }, []);
        for (var i = 0; i < listTodos.length; i++) {
            var tId = String(safeCall(function() { return listTodos[i].id(); }, ""));
            if (tId) {
                bucketSets[key][tId] = true;
            }
        }
        return listTodos;
    }

    captureBucketIDs("trash");
    var inboxTodos = captureBucketIDs("inbox");
    var todayTodos = captureBucketIDs("today");
    var upcomingTodos = captureBucketIDs("upcoming");
    var anytimeTodos = captureBucketIDs("anytime");
    var somedayTodos = captureBucketIDs("someday");
    var logbookTodos = [];
    if (includeCompleted && builtInLists.logbook) {
        logbookTodos = safeCall(function() { return builtInLists.logbook.toDos(); }, []);
    }

    function recordTodo(t) {
        var tId = String(safeCall(function() { return t.id(); }, ""));
        if (!tId) return;
        if (projectIDSet[tId]) return;
        if (bucketSets.trash[tId]) return;
        if (seenTodoByID[tId]) return;

        var status = normalizeStatus(safeCall(function() { return t.status(); }, "open"));
        if (!includeCompleted && status !== "open") return;

        var proj = safeCall(function() { return t.project(); }, null);
        var projID = proj ? String(safeCall(function() { return proj.id(); }, "")) : null;
        var projName = proj ? String(safeCall(function() { return proj.name(); }, "")).trim() : null;

        var area = safeCall(function() { return t.area(); }, null);
        var areaID = area ? String(safeCall(function() { return area.id(); }, "")) : null;
        var areaName = area ? String(safeCall(function() { return area.name(); }, "")).trim() : null;

        seenTodoByID[tId] = true;
        todos.push({
            id: tId,
            name: String(safeCall(function() { return t.name(); }, "")).trim(),
            notes: String(safeCall(function() { return t.notes(); }, "")),
            status: status,
            areaID: areaID || null,
            areaName: areaName || null,
            projectID: projID || null,
            projectName: projName || null,
            tagNames: splitTags(safeCall(function() { return t.tagNames(); }, "")),
            dueDate: isoDate(safeCall(function() { return t.dueDate(); }, null)),
            activationDate: isoDate(safeCall(function() { return t.activationDate(); }, null)),
            completionDate: isoDate(safeCall(function() { return t.completionDate(); }, null)),
            isInInbox: !!bucketSets.inbox[tId],
            isInToday: !!bucketSets.today[tId],
            isInUpcoming: !!bucketSets.upcoming[tId],
            isInAnytime: !!bucketSets.anytime[tId],
            isInSomeday: !!bucketSets.someday[tId]
        });
    }

    function recordArray(arr) {
        for (var i = 0; i < arr.length; i++) {
            recordTodo(arr[i]);
        }
    }

    recordArray(inboxTodos);
    recordArray(todayTodos);
    recordArray(upcomingTodos);
    recordArray(anytimeTodos);
    recordArray(somedayTodos);

    for (var pi = 0; pi < rawProjects.length; pi++) {
        var projObj = rawProjects[pi];
        var projStatus = normalizeStatus(safeCall(function() { return projObj.status(); }, "open"));
        if (!includeCompleted && projStatus !== "open") continue;
        recordArray(safeCall(function() { return projObj.toDos(); }, []));
    }

    for (var ai = 0; ai < rawAreas.length; ai++) {
        recordArray(safeCall(function() { return rawAreas[ai].toDos(); }, []));
    }

    if (includeCompleted) {
        recordArray(logbookTodos);
    }

    return JSON.stringify({
        areas: areas,
        projects: projects,
        todos: todos
    });
}
"""#

    public init() {}

    public func isThings3Installed() -> Bool {
        if FileManager.default.fileExists(atPath: Self.defaultAppPath) {
            return true
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) != nil
    }

    public func fetchSnapshot(includeCompleted: Bool) async throws -> Things3Snapshot {
        guard isThings3Installed() else {
            throw Things3ImportError.thingsNotInstalled
        }

        let flag = includeCompleted ? "1" : "0"
        let outputData = try await Self.runOSAScript(script: Self.exportJXAScript, arguments: [flag], timeout: Self.timeoutSeconds)
        return try Self.decodeSnapshot(from: outputData)
    }

    public static func decodeSnapshot(from data: Data) throws -> Things3Snapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = fractional.date(from: raw) {
                return d
            }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let d = standard.date(from: raw) {
                return d
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        do {
            return try decoder.decode(Things3Snapshot.self, from: data)
        } catch {
            throw Things3ImportError.invalidPayload(error.localizedDescription)
        }
    }

    private static func runOSAScript(script: String, arguments: [String], timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let queue = DispatchQueue(label: "ThingsReminders.Things3ImportOSAScript")
            queue.async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-l", "JavaScript", "-e", script] + arguments

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let lock = NSLock()
                var finished = false
                var timedOut = false

                let timeoutWorkItem = DispatchWorkItem {
                    lock.lock()
                    if !finished {
                        timedOut = true
                        if process.isRunning {
                            process.terminate()
                        }
                    }
                    lock.unlock()
                }

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: Things3ImportError.scriptExecutionFailed(error.localizedDescription))
                    return
                }

                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutWorkItem)

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                lock.lock()
                finished = true
                let didTimeout = timedOut
                lock.unlock()
                timeoutWorkItem.cancel()

                if didTimeout {
                    continuation.resume(throwing: Things3ImportError.automationTimedOut)
                    return
                }

                guard process.terminationStatus == 0 else {
                    let stderrText = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if stderrText.contains("-1743") {
                        continuation.resume(throwing: Things3ImportError.automationPermissionDenied)
                    } else if stderrText.contains("-1712") {
                        continuation.resume(throwing: Things3ImportError.automationTimedOut)
                    } else {
                        continuation.resume(throwing: Things3ImportError.scriptExecutionFailed(stderrText.isEmpty ? "exit code \(process.terminationStatus)" : stderrText))
                    }
                    return
                }

                guard !stdoutData.isEmpty else {
                    continuation.resume(throwing: Things3ImportError.invalidPayload("返回内容为空"))
                    return
                }

                continuation.resume(returning: stdoutData)
            }
        }
    }
}

public struct Things3Importer {
    private static let inboxNames: Set<String> = ["收件箱", "inbox"]
    private static let reservedNames: Set<String> = ["收件箱", "inbox", "已归档", "archive", "某天", "someday"]

    public static func buildDraft(
        from todo: Things3Todo,
        targetListID: String?,
        isInboxPoolList: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReminderDraft {
        let parsedNotes = NotesCodec.parse(todo.notes)
        var tagCandidates = parsedNotes.tags + todo.tagNames

        if todo.status == .canceled {
            tagCandidates.append("canceled")
        }

        let startOfToday = calendar.startOfDay(for: now)
        let dueDate: Date?

        if todo.isInSomeday {
            dueDate = nil
            tagCandidates.append("someday")
        } else if todo.isInToday {
            dueDate = startOfToday
        } else if todo.isInUpcoming, let act = todo.activationDate {
            dueDate = calendar.startOfDay(for: act)
        } else if let act = todo.activationDate {
            dueDate = calendar.startOfDay(for: act)
        } else if todo.isInAnytime && isInboxPoolList && !todo.isInInbox && todo.status == .open {
            dueDate = nil
            tagCandidates.append("anytime")
        } else {
            dueDate = nil
        }

        let normalizedTags = NotesCodec.normalizeTags(tagCandidates)
        let deadlineDate = todo.dueDate.map { calendar.startOfDay(for: $0) }
        let cleanTitle = todo.name.trimmingCharacters(in: .whitespacesAndNewlines)

        return ReminderDraft(
            title: cleanTitle.isEmpty ? "无标题待办" : cleanTitle,
            listID: targetListID,
            notesBody: parsedNotes.body,
            checklist: parsedNotes.checklist,
            tags: normalizedTags,
            dueDate: dueDate,
            hasDueTime: false,
            deadlineDate: deadlineDate
        )
    }

    public static func importSnapshot(
        _ snapshot: Things3Snapshot,
        into store: RemindersStoreProtocol,
        options: Things3ImportOptions = Things3ImportOptions(),
        now: Date = Date(),
        calendar: Calendar = .current,
        onProgress: (@Sendable (Things3ImportProgress) -> Void)? = nil
    ) async throws -> Things3ImportReport {
        guard store.authorizationState() == .fullAccess else {
            throw Things3ImportError.remindersPermissionDenied
        }

        var report = Things3ImportReport()
        let existingLists = await store.fetchLists()
        let existingReminders = try await store.fetchAllReminders().filter { !AppConfigCodec.isConfigReminder($0) && TrashEntry(record: $0) == nil }

        var listByLowerTitle: [String: ReminderList] = [:]
        for list in existingLists {
            let key = list.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if listByLowerTitle[key] == nil {
                listByLowerTitle[key] = list
            }
        }

        func resolvedAreaListTitle(_ rawName: String) -> String {
            let clean = ReminderList.sanitizedAreaName(rawName)
            guard !clean.isEmpty else { return options.standaloneProjectAreaName }
            if Self.reservedNames.contains(clean.lowercased()) {
                // Reuse lists from older imports instead of duplicating them.
                let legacy = "\(clean)（分区）"
                return listByLowerTitle[legacy.lowercased()] != nil ? legacy : "\(clean)（清单）"
            }
            return clean
        }

        func ensureList(title: String, colorHex: String) async throws -> ReminderList {
            let key = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let existing = listByLowerTitle[key] {
                return existing
            }
            let created = try await store.createList(title: title, colorHex: colorHex)
            listByLowerTitle[key] = created
            report.createdLists += 1
            return created
        }

        // Resolve writable Inbox list
        let inboxPoolIDs: Set<String> = {
            var ids: Set<String> = []
            for list in existingLists where !list.isProjectList {
                let norm = list.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if list.isDefault || inboxNames.contains(norm) {
                    ids.insert(list.id)
                }
            }
            return ids
        }()

        let primaryInboxList: ReminderList = try await {
            let writablePlain = existingLists.filter { !$0.isProjectList && $0.allowsContentModifications }
            if let zh = writablePlain.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == "收件箱" }) {
                return zh
            }
            if let en = writablePlain.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "inbox" }) {
                return en
            }
            if let def = existingLists.first(where: \.isDefault), !def.isProjectList, def.allowsContentModifications {
                return def
            }
            return try await ensureList(title: "收件箱", colorHex: "#2D8CFF")
        }()

        var allInboxIDs = inboxPoolIDs
        allInboxIDs.insert(primaryInboxList.id)

        // Ensure Area lists
        var areaListIDByID: [String: String] = [:]
        var areaNameByID: [String: String] = [:]
        var areaListIDByName: [String: String] = [:]

        for area in snapshot.areas {
            let safeName = resolvedAreaListTitle(area.name)
            areaNameByID[area.id] = safeName
            let list = try await ensureList(title: safeName, colorHex: "#34A853")
            areaListIDByID[area.id] = list.id
            areaListIDByName[area.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = list.id
        }

        // Ensure group lists ("清单/分组")
        var projectListIDByID: [String: String] = [:]
        var projectListIDByName: [String: String] = [:]

        let standaloneAreaName = resolvedAreaListTitle(options.standaloneProjectAreaName)
        for project in snapshot.projects {
            if !options.includeCompleted && project.status != .open {
                continue
            }
            let parentAreaName: String
            if let areaID = project.areaID, let mapped = areaNameByID[areaID] {
                parentAreaName = mapped
            } else if let rawAreaName = project.areaName?.trimmingCharacters(in: .whitespacesAndNewlines), !rawAreaName.isEmpty {
                parentAreaName = resolvedAreaListTitle(rawAreaName)
            } else {
                parentAreaName = standaloneAreaName
            }
            let cleanProjectTitle = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanProjectTitle.isEmpty else { continue }
            let fullTitle = ReminderList.formattedProjectListTitle(
                area: parentAreaName,
                project: cleanProjectTitle,
                archived: project.status != .open
            )
            let list = try await ensureList(title: fullTitle, colorHex: "#509CFF")
            projectListIDByID[project.id] = list.id
            projectListIDByName[cleanProjectTitle.lowercased()] = list.id
        }

        func dedupKey(listID: String, title: String, isCompleted: Bool) -> String {
            let normTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return "\(listID)|\(normTitle)|\(isCompleted ? 1 : 0)"
        }

        var existingKeys: Set<String> = Set(existingReminders.map {
            dedupKey(listID: $0.listID, title: $0.title, isCompleted: $0.isCompleted)
        })

        let todosToImport = options.includeCompleted
            ? snapshot.todos
            : snapshot.todos.filter { $0.status == .open }

        let total = todosToImport.count
        for (index, todo) in todosToImport.enumerated() {
            let displayTitle = todo.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "无标题待办" : todo.name.trimmingCharacters(in: .whitespacesAndNewlines)

            var targetListID = primaryInboxList.id
            if let projID = todo.projectID, let mapped = projectListIDByID[projID] {
                targetListID = mapped
            } else if let projName = todo.projectName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                      let mapped = projectListIDByName[projName] {
                targetListID = mapped
            } else if let areaID = todo.areaID, let mapped = areaListIDByID[areaID] {
                targetListID = mapped
            } else if let rawArea = todo.areaName?.trimmingCharacters(in: .whitespacesAndNewlines), !rawArea.isEmpty {
                let areaKey = rawArea.lowercased()
                if let mapped = areaListIDByName[areaKey] {
                    targetListID = mapped
                } else {
                    do {
                        let safeArea = resolvedAreaListTitle(rawArea)
                        let createdArea = try await ensureList(title: safeArea, colorHex: "#34A853")
                        areaListIDByName[areaKey] = createdArea.id
                        targetListID = createdArea.id
                    } catch {
                        report.failedTasks += 1
                        report.errors.append("创建清单「\(rawArea)」失败：\(error.localizedDescription)")
                        onProgress?(Things3ImportProgress(processed: index + 1, total: total, currentTitle: displayTitle))
                        continue
                    }
                }
            }

            let isCompletedTarget = (todo.status != .open)
            let key = dedupKey(listID: targetListID, title: displayTitle, isCompleted: isCompletedTarget)
            if options.skipDuplicates && existingKeys.contains(key) {
                report.skippedDuplicates += 1
                onProgress?(Things3ImportProgress(processed: index + 1, total: total, currentTitle: displayTitle))
                continue
            }

            let draft = buildDraft(
                from: todo,
                targetListID: targetListID,
                isInboxPoolList: allInboxIDs.contains(targetListID),
                now: now,
                calendar: calendar
            )

            do {
                var created = try await store.createReminder(draft)
                if isCompletedTarget {
                    created.isCompleted = true
                    created.completionDate = todo.completionDate ?? now
                    created = try await store.updateReminder(created)
                }
                existingKeys.insert(key)
                report.createdTasks += 1
            } catch {
                report.failedTasks += 1
                report.errors.append("「\(displayTitle)」：\(error.localizedDescription)")
            }

            onProgress?(Things3ImportProgress(processed: index + 1, total: total, currentTitle: displayTitle))
        }

        return report
    }
}
