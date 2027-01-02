import Foundation

public struct AIMessage: Codable, Equatable, Sendable {
    public let role: String
    public let content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

public enum TaskRevision: String, CaseIterable, Sendable {
    case subtasks = "拆分子任务"
    case checklist = "提取检查项"
    case notes = "优化描述"
}

public struct AIPlannedTask: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var notes: String
    public var dueDate: Date?
    public var hasDueTime: Bool
    public var priority: TaskPriority
    public var tags: [String]
    public var subtasks: [String]

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        dueDate: Date? = nil,
        hasDueTime: Bool = false,
        priority: TaskPriority = .none,
        tags: [String] = [],
        subtasks: [String] = []
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.dueDate = dueDate
        self.hasDueTime = hasDueTime
        self.priority = priority
        self.tags = tags
        self.subtasks = subtasks
    }
}

public struct AIPlanResult: Sendable {
    public let tasks: [AIPlannedTask]
    public let assistantMessage: String

    public init(tasks: [AIPlannedTask], assistantMessage: String) {
        self.tasks = tasks
        self.assistantMessage = assistantMessage
    }
}

public enum DeepSeekAIServiceError: LocalizedError {
    case notConfigured
    case invalidURL
    case httpStatus(Int, String)
    case invalidResponse
    case noTasks

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先在设置中填写 DeepSeek API Key。"
        case .invalidURL:
            return "DeepSeek Base URL 无效。"
        case .httpStatus(let code, let body):
            let detail = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty ? "DeepSeek 请求失败（HTTP \(code)）。" : "DeepSeek 请求失败（HTTP \(code)）：\(detail.prefix(240))"
        case .invalidResponse:
            return "DeepSeek 返回了无法识别的响应。"
        case .noTasks:
            return "AI 没有生成可创建的任务，请换一种描述。"
        }
    }
}

public struct DeepSeekAIService: Sendable {
    public let configuration: AIConfiguration
    private let session: URLSession

    public init(configuration: AIConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    public func planTasks(
        messages: [AIMessage],
        previousPlan: [AIPlannedTask] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> AIPlanResult {
        guard configuration.isConfigured else { throw DeepSeekAIServiceError.notConfigured }
        guard var base = URL(string: configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw DeepSeekAIServiceError.invalidURL
        }
        if base.path.hasSuffix("/") {
            base.deleteLastPathComponent()
        }
        let endpoint = base.appendingPathComponent("chat/completions")

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let systemPrompt = """
        你是 ThingsReminders 的任务规划助手。当前时间是 \(formatter.string(from: now))。
        用户会把一段自然语言或杂乱事项交给你。请把内容整理成可执行的待办任务和子任务。
        必须调用 create_tasks 工具返回结果。不要创建重复任务，不要臆造日期。
        如果用户明确写了日期或时间，due_date 使用 ISO 8601 或 yyyy-MM-dd HH:mm；没有明确时间则省略 due_date。
        每个任务可以包含 notes、tags、priority 和 subtasks。priority 只能是 high、medium、low、none。
        subtasks 是字符串数组。任务标题应简洁、可执行。
        """

        var chatMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        if !previousPlan.isEmpty {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let planData = try? encoder.encode(previousPlan.map(PlanPayload.init)),
               let planString = String(data: planData, encoding: .utf8) {
                chatMessages.append([
                    "role": "system",
                    "content": "当前预览计划如下。用户的新消息可能是修改意见，请返回完整的新计划：\n\(planString)"
                ])
            }
        }
        for message in messages {
            chatMessages.append(["role": message.role, "content": message.content])
        }

        let tools: [[String: Any]] = [[
            "type": "function",
            "function": [
                "name": "create_tasks",
                "description": "创建经过整理的任务及其子任务",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "tasks": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "title": ["type": "string"],
                                    "notes": ["type": "string"],
                                    "due_date": ["type": "string"],
                                    "priority": ["type": "string", "enum": ["high", "medium", "low", "none"]],
                                    "tags": ["type": "array", "items": ["type": "string"]],
                                    "subtasks": ["type": "array", "items": ["type": "string"]]
                                ],
                                "required": ["title"]
                            ]
                        ]
                    ],
                    "required": ["tasks"]
                ]
            ]
        ]]

        let body: [String: Any] = [
            "model": configuration.model,
            "messages": chatMessages,
            "tools": tools,
            "tool_choice": "auto",
            "temperature": 0.2
        ]
        let requestData = try JSONSerialization.data(withJSONObject: body)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = requestData

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DeepSeekAIServiceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw DeepSeekAIServiceError.httpStatus(http.statusCode, bodyText)
        }
        return try Self.parseResponse(data, now: now, calendar: calendar)
    }

    internal static func parseResponse(_ data: Data, now: Date = Date(), calendar: Calendar = .current) throws -> AIPlanResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw DeepSeekAIServiceError.invalidResponse
        }
        let content = (message["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let toolCalls = message["tool_calls"] as? [[String: Any]] {
            for call in toolCalls {
                guard let function = call["function"] as? [String: Any],
                      function["name"] as? String == "create_tasks",
                      let arguments = function["arguments"] as? String else { continue }
                let tasks = parseTasks(from: arguments, now: now, calendar: calendar)
                if !tasks.isEmpty {
                    let summary = content.isEmpty ? "已整理出 \(tasks.count) 个待办任务。" : content
                    return AIPlanResult(tasks: tasks, assistantMessage: summary)
                }
            }
        }
        if let tasks = parseTasksFromContent(content, now: now, calendar: calendar), !tasks.isEmpty {
            return AIPlanResult(tasks: tasks, assistantMessage: content.isEmpty ? "已整理出 \(tasks.count) 个待办任务。" : content)
        }
        throw DeepSeekAIServiceError.noTasks
    }

    internal static func parseTasks(from arguments: String, now: Date = Date(), calendar: Calendar = .current) -> [AIPlannedTask] {
        guard let data = arguments.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTasks = root["tasks"] as? [[String: Any]] else { return [] }
        return rawTasks.compactMap { rawTask in
            guard let title = (rawTask["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { return nil }
            let notes = (rawTask["notes"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let dueRaw = (rawTask["due_date"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedDue = parseDate(dueRaw, now: now, calendar: calendar)
            let priority = parsePriority(rawTask["priority"] as? String)
            let tags = (rawTask["tags"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let subtasks = (rawTask["subtasks"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return AIPlannedTask(
                title: title,
                notes: notes,
                dueDate: parsedDue.date,
                hasDueTime: parsedDue.hasTime,
                priority: priority,
                tags: tags,
                subtasks: subtasks
            )
        }
    }

    private static func parseTasksFromContent(_ content: String, now: Date, calendar: Calendar) -> [AIPlannedTask]? {
        let cleaned = content
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}") {
            let json = String(cleaned[start...end])
            let parsed = parseTasks(from: json, now: now, calendar: calendar)
            if !parsed.isEmpty { return parsed }
        }
        let lines = cleaned.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"^\s*(?:[-*•]|\d+[.)、])\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard !lines.isEmpty else { return nil }
        return lines.prefix(50).map { AIPlannedTask(title: $0) }
    }

    private static func parsePriority(_ raw: String?) -> TaskPriority {
        switch raw?.lowercased() {
        case "high", "高": return .high
        case "medium", "中": return .medium
        case "low", "低": return .low
        default: return .none
        }
    }

    private static func parseDate(_ raw: String?, now: Date, calendar: Calendar) -> (date: Date?, hasTime: Bool) {
        guard let raw, !raw.isEmpty else { return (nil, false) }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return (date, true) }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return (date, true) }

        let patterns = ["yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm", "yyyy-MM-dd", "yyyy/MM/dd"]
        for pattern in patterns {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = pattern
            if let date = formatter.date(from: raw) {
                return (date, pattern.contains("HH"))
            }
        }
        return (nil, false)
    }

    private struct PlanPayload: Encodable {
        let title: String
        let notes: String
        let dueDate: Date?
        let priority: String
        let tags: [String]
        let subtasks: [String]

        init(_ task: AIPlannedTask) {
            title = task.title
            notes = task.notes
            dueDate = task.dueDate
            priority = task.priority == .none ? "none" : task.priority == .high ? "high" : task.priority == .medium ? "medium" : "low"
            tags = task.tags
            subtasks = task.subtasks
        }
    }
}
