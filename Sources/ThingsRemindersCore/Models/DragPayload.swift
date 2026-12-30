import Foundation

public enum DragKind: String, Equatable, Codable, Sendable {
    case tasks
    case project
}

public enum DragPayload: Equatable, Sendable {
    case tasks([String])
    case project(String)

    private static let tasksPrefix = "things-tasks:"
    private static let projectPrefix = "things-project:"

    private struct WirePayload: Codable {
        let kind: DragKind
        let ids: [String]?
        let id: String?
    }

    public var kind: DragKind {
        switch self {
        case .tasks: return .tasks
        case .project: return .project
        }
    }

    public var encoded: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let wire: WirePayload
        switch self {
        case .tasks(let ids):
            let clean = ids.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            wire = WirePayload(kind: .tasks, ids: clean, id: nil)
        case .project(let listID):
            wire = WirePayload(kind: .project, ids: nil, id: listID)
        }
        if let data = try? encoder.encode(wire), let json = String(data: data, encoding: .utf8) {
            return json
        }
        switch self {
        case .tasks(let ids):
            let clean = ids.filter { !$0.isEmpty }
            return "\(Self.tasksPrefix)\(clean.joined(separator: ","))"
        case .project(let listID):
            return "\(Self.projectPrefix)\(listID)"
        }
    }

    public static func parse(_ raw: String) -> DragPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
           let wire = try? JSONDecoder().decode(WirePayload.self, from: data) {
            switch wire.kind {
            case .tasks:
                let ids = (wire.ids ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                guard !ids.isEmpty else { return nil }
                return .tasks(ids)
            case .project:
                guard let id = wire.id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }
                return .project(id)
            }
        }

        // Backwards-compatible fallback parsing for legacy colon-delimited payloads.
        if raw.hasPrefix(projectPrefix) {
            let id = String(raw.dropFirst(projectPrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { return nil }
            return .project(id)
        }
        if raw.hasPrefix(tasksPrefix) {
            let body = String(raw.dropFirst(tasksPrefix.count))
            let ids = body
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !ids.isEmpty else { return nil }
            return .tasks(ids)
        }
        return nil
    }
}
