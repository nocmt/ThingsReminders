import Foundation

public struct AreaGroup: Identifiable, Hashable, Sendable {
    public let name: String
    public let directLists: [ReminderList]
    public let projectLists: [ReminderList]

    public var directList: ReminderList? {
        directLists.first
    }

    public var id: String { name }

    public var colorHex: String {
        directLists.first?.colorHex ?? projectLists.first?.colorHex ?? "#509CFF"
    }

    public var allowsContentModifications: Bool {
        if !directLists.isEmpty {
            return directLists.allSatisfy(\.allowsContentModifications)
        }
        return projectLists.allSatisfy(\.allowsContentModifications)
    }

    public init(name: String, directLists: [ReminderList], projectLists: [ReminderList]) {
        self.name = name
        self.directLists = directLists
        self.projectLists = projectLists
    }

    public init(name: String, directList: ReminderList?, projectLists: [ReminderList]) {
        self.init(
            name: name,
            directLists: directList.map { [$0] } ?? [],
            projectLists: projectLists
        )
    }
}

public struct ReminderList: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String {
        didSet {
            if oldValue != title {
                let comps = Self.parseTitleComponents(from: title)
                parsedIsArchived = comps.isArchived
                parsedIsSomeday = comps.isSomeday
                parsedAreaName = comps.area
                parsedProjectTitle = comps.project
            }
        }
    }
    public var sourceTitle: String
    public var colorHex: String
    public var isDefault: Bool
    public var allowsContentModifications: Bool

    private var parsedIsArchived: Bool
    private var parsedIsSomeday: Bool
    private var parsedAreaName: String
    private var parsedProjectTitle: String?

    public init(
        id: String,
        title: String,
        sourceTitle: String = "",
        colorHex: String = "#509CFF",
        isDefault: Bool = false,
        allowsContentModifications: Bool = true
    ) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.allowsContentModifications = allowsContentModifications
        let comps = Self.parseTitleComponents(from: title)
        self.parsedIsArchived = comps.isArchived
        self.parsedIsSomeday = comps.isSomeday
        self.parsedAreaName = comps.area
        self.parsedProjectTitle = comps.project
    }

    public static func == (lhs: ReminderList, rhs: ReminderList) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.sourceTitle == rhs.sourceTitle
            && lhs.colorHex == rhs.colorHex
            && lhs.isDefault == rhs.isDefault
            && lhs.allowsContentModifications == rhs.allowsContentModifications
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(sourceTitle)
        hasher.combine(colorHex)
        hasher.combine(isDefault)
        hasher.combine(allowsContentModifications)
    }

    public static let archivePrefix = "已归档"
    private static let recognizedArchivePrefixes: Set<String> = ["已归档", "archive"]
    public static let somedayPrefix = "某天"
    private static let recognizedSomedayPrefixes: Set<String> = ["某天", "someday"]
    public static let standaloneProjectPrefix = "项目"
    private static let recognizedStandaloneProjectPrefixes: Set<String> = ["项目", "project"]

    private static func parsePlainAreaAndProject(from text: String) -> (area: String, project: String)? {
        guard let slashIndex = text.firstIndex(where: { $0 == "/" || $0 == "／" }) else {
            return nil
        }
        let area = text[..<slashIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        let projectStart = text.index(after: slashIndex)
        let project = text[projectStart...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !area.isEmpty, !project.isEmpty else {
            return nil
        }
        if recognizedStandaloneProjectPrefixes.contains(area.lowercased()) {
            return (area: "", project: project)
        }
        return (area: area, project: project)
    }

    /// Parses a pure-text list title such as `"工作"`, `"工作/项目1"`,
    /// `"某天/工作/项目1"`, `"已归档/工作"`, or `"已归档/工作/项目1"`
    /// into archive/someday state, area, and optional project.
    public static func parseTitleComponents(from rawTitle: String) -> (isArchived: Bool, isSomeday: Bool, area: String, project: String?) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let slashIndex = trimmed.firstIndex(where: { $0 == "/" || $0 == "／" }) {
            let head = trimmed[..<slashIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            let tailStart = trimmed.index(after: slashIndex)
            let remainder = trimmed[tailStart...].trimmingCharacters(in: .whitespacesAndNewlines)
            let headLower = head.lowercased()
            if recognizedArchivePrefixes.contains(headLower), !remainder.isEmpty {
                if let parsed = parsePlainAreaAndProject(from: remainder) {
                    return (isArchived: true, isSomeday: false, area: parsed.area, project: parsed.project)
                }
                return (isArchived: true, isSomeday: false, area: remainder, project: nil)
            }
            if recognizedSomedayPrefixes.contains(headLower), !remainder.isEmpty {
                if let parsed = parsePlainAreaAndProject(from: remainder) {
                    return (isArchived: false, isSomeday: true, area: parsed.area, project: parsed.project)
                }
                return (isArchived: false, isSomeday: true, area: remainder, project: nil)
            }
        }
        if let parsed = parsePlainAreaAndProject(from: trimmed) {
            return (isArchived: false, isSomeday: false, area: parsed.area, project: parsed.project)
        }
        return (isArchived: false, isSomeday: false, area: trimmed, project: nil)
    }

    /// Parses a pure-text `"分区/项目"` (or `"某天/分区/项目"` / `"已归档/分区/项目"` / full-width `／`) list title
    /// into its Area and Project components. Returns `nil` for plain lists or
    /// when either side is empty after trimming whitespace.
    public static func parseAreaAndProject(from rawTitle: String) -> (area: String, project: String)? {
        let comps = parseTitleComponents(from: rawTitle)
        guard let project = comps.project else {
            return nil
        }
        return (area: comps.area, project: project)
    }

    public static func sanitizedAreaName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "／", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func formattedProjectListTitle(area: String, project: String, archived: Bool = false, someday: Bool = false) -> String {
        let cleanArea = sanitizedAreaName(area)
        let cleanProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleanArea.isEmpty ? "\(standaloneProjectPrefix)/\(cleanProject)" : "\(cleanArea)/\(cleanProject)"
        if archived {
            return "\(archivePrefix)/\(base)"
        }
        if someday {
            return "\(somedayPrefix)/\(base)"
        }
        return base
    }

    public static func activeTitle(for rawTitle: String) -> String {
        let comps = parseTitleComponents(from: rawTitle)
        if let project = comps.project {
            return formattedProjectListTitle(area: comps.area, project: project)
        }
        return comps.area
    }

    public static func unarchivedTitle(for rawTitle: String) -> String {
        activeTitle(for: rawTitle)
    }

    public static func archivedTitle(for rawTitle: String) -> String {
        let base = activeTitle(for: rawTitle)
        guard !base.isEmpty else { return archivePrefix }
        return "\(archivePrefix)/\(base)"
    }

    public static func somedayTitle(for rawTitle: String) -> String {
        let base = activeTitle(for: rawTitle)
        guard !base.isEmpty else { return somedayPrefix }
        return "\(somedayPrefix)/\(base)"
    }

    public var isArchived: Bool {
        parsedIsArchived
    }

    public var isSomeday: Bool {
        parsedIsSomeday
    }

    public var parsedAreaAndProject: (area: String, project: String)? {
        guard let project = parsedProjectTitle else { return nil }
        return (area: parsedAreaName, project: project)
    }

    public var isProjectList: Bool {
        parsedProjectTitle != nil
    }

    public var hasArea: Bool {
        !parsedAreaName.isEmpty
    }

    public var isStandaloneProject: Bool {
        parsedProjectTitle != nil && parsedAreaName.isEmpty
    }

    public var areaName: String {
        parsedAreaName
    }

    public var displayTitle: String {
        parsedProjectTitle ?? parsedAreaName
    }

    public var qualifiedDisplayTitle: String {
        guard let project = parsedProjectTitle else { return title }
        return parsedAreaName.isEmpty ? project : "\(parsedAreaName) / \(project)"
    }
}
