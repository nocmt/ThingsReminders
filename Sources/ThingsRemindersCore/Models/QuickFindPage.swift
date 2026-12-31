import Foundation

/// A single display order for mouse selection, keyboard navigation and expanding results.
public struct QuickFindPage {
    public enum Group: String, CaseIterable, Hashable {
        case tasks = "任务", tags = "标签", lists = "清单", smart = "智能列表"
    }

    public enum Row: Identifiable {
        case match(QuickFindMatch)
        case more(Group, Int)

        public var id: String {
            switch self {
            case .match(let result): return result.id
            case .more(let group, _): return "more:\(group.rawValue)"
            }
        }
    }

    public let rows: [Row]
    public let headings: [Int: Group]

    public init(_ results: [QuickFindMatch], expanded: Set<Group> = [], navigation: Bool = false) {
        var groups: [Group: [QuickFindMatch]] = [:]
        var seen = Set<String>()
        for result in results where seen.insert(result.id).inserted {
            let group: Group
            switch result {
            case .reminder: group = .tasks
            case .tag: group = .tags
            case .destination(.smart, _, _, _, _): group = .smart
            case .destination: group = .lists
            }
            groups[group, default: []].append(result)
        }
        var rows: [Row] = []
        var headings: [Int: Group] = [:]
        for group in navigation ? [.smart, .lists] : Group.allCases {
            guard let matches = groups[group] else { continue }
            headings[rows.count] = group
            let limit = navigation || expanded.contains(group) ? matches.count : min(5, matches.count)
            rows += matches.prefix(limit).map(Row.match)
            if matches.count > limit { rows.append(.more(group, matches.count - limit)) }
        }
        self.rows = rows
        self.headings = headings
    }
}
