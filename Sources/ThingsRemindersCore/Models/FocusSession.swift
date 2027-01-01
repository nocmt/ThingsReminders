import Foundation

public enum FocusTimerMode: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case pomodoro
    case stopwatch

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pomodoro: return "番茄计时"
        case .stopwatch: return "正计时"
        }
    }

    public var defaultDuration: TimeInterval {
        switch self {
        case .pomodoro: return 25 * 60
        case .stopwatch: return 0
        }
    }
}

public enum FocusStopwatchDial {
    public static let tickCount = 60
    public static let trailLength = 20

    public static func headTick(for elapsed: TimeInterval) -> Int {
        let seconds = max(0, Int(elapsed.rounded(.down)))
        return seconds % tickCount
    }

    public static func isTickActive(_ tick: Int, elapsed: TimeInterval) -> Bool {
        guard elapsed >= 1 else { return false }
        let normalizedTick = (tick % tickCount + tickCount) % tickCount
        let distanceBehindHead = (headTick(for: elapsed) - normalizedTick + tickCount) % tickCount
        return distanceBehindHead < trailLength
    }
}

public struct FocusSession: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let taskID: String?
    public let taskTitle: String
    public let mode: FocusTimerMode
    public let startedAt: Date
    public let endedAt: Date
    public let duration: TimeInterval
    public let completed: Bool

    public init(
        id: UUID = UUID(),
        taskID: String?,
        taskTitle: String,
        mode: FocusTimerMode,
        startedAt: Date,
        endedAt: Date,
        duration: TimeInterval,
        completed: Bool
    ) {
        self.id = id
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.mode = mode
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = max(0, duration)
        self.completed = completed
    }
}

public final class FocusSessionStore {
    public static let shared = FocusSessionStore()

    public let baseDirectory: URL
    private let fileManager: FileManager

    public init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
            self.baseDirectory = documents.appendingPathComponent("ThingsReminders", isDirectory: true)
        }
    }

    public var fileURL: URL {
        baseDirectory.appendingPathComponent("focus-sessions.json")
    }

    public func load() throws -> [FocusSession] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([FocusSession].self, from: data)
    }

    public func save(_ sessions: [FocusSession]) throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(sessions)
        try data.write(to: fileURL, options: .atomic)
    }

    public func append(_ session: FocusSession) throws -> [FocusSession] {
        var sessions = try load()
        sessions.append(session)
        try save(sessions)
        return sessions
    }
}
