import Foundation

public struct SemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(_ raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        if let plusIndex = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIndex])
        }
        guard !trimmed.isEmpty else { return nil }

        let coreString: String
        let prereleaseIdentifiers: [String]
        if let dashIndex = trimmed.firstIndex(of: "-") {
            coreString = String(trimmed[..<dashIndex])
            let preString = String(trimmed[trimmed.index(after: dashIndex)...])
            guard !preString.isEmpty else { return nil }
            let parts = preString.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) }) else {
                return nil
            }
            prereleaseIdentifiers = parts
        } else {
            coreString = trimmed
            prereleaseIdentifiers = []
        }

        let coreParts = coreString.split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 2 || coreParts.count == 3 else { return nil }

        var numbers: [Int] = []
        numbers.reserveCapacity(3)
        for part in coreParts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(part), value >= 0 else {
                return nil
            }
            numbers.append(value)
        }
        if numbers.count == 2 {
            numbers.append(0)
        }

        self.init(
            major: numbers[0],
            minor: numbers[1],
            patch: numbers[2],
            prerelease: prereleaseIdentifiers
        )
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return core
        }
        return "\(core)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease.isEmpty, rhs.prerelease.isEmpty) {
        case (true, true):
            return false
        case (true, false):
            return false
        case (false, true):
            return true
        case (false, false):
            let count = min(lhs.prerelease.count, rhs.prerelease.count)
            for idx in 0..<count {
                let a = lhs.prerelease[idx]
                let b = rhs.prerelease[idx]
                if a == b { continue }

                let aNum = Int(a).flatMap { a.allSatisfy(\.isNumber) ? $0 : nil }
                let bNum = Int(b).flatMap { b.allSatisfy(\.isNumber) ? $0 : nil }

                switch (aNum, bNum) {
                case let (x?, y?):
                    return x < y
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return a < b
                }
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }
    }
}

public struct AppReleaseInfo: Equatable, Hashable, Sendable {
    public let version: String
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let dmgFileName: String?
    public let dmgSizeBytes: Int64?
    public let publishedAt: Date?

    public init(
        version: String,
        tagName: String,
        title: String,
        releaseNotes: String,
        htmlURL: URL,
        dmgDownloadURL: URL? = nil,
        dmgFileName: String? = nil,
        dmgSizeBytes: Int64? = nil,
        publishedAt: Date? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgFileName = dmgFileName
        self.dmgSizeBytes = dmgSizeBytes
        self.publishedAt = publishedAt
    }
}

public enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String, latestVersion: String?, checkedAt: Date)
    case updateAvailable(currentVersion: String, release: AppReleaseInfo, checkedAt: Date)
    case failed(currentVersion: String, message: String)

    public var availableRelease: AppReleaseInfo? {
        if case .updateAvailable(_, let release, _) = self {
            return release
        }
        return nil
    }

    public var isChecking: Bool {
        if case .checking = self {
            return true
        }
        return false
    }
}

public enum AppUpdateError: LocalizedError, Equatable, Sendable {
    case invalidCurrentVersion(String)
    case networkError(String)
    case httpError(statusCode: Int, message: String?)
    case rateLimited(resetDate: Date?)
    case noPublishedRelease
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCurrentVersion(let ver):
            return "无法识别当前版本号（\(ver)）。"
        case .networkError(let message):
            return "网络连接失败：\(message)"
        case .httpError(let statusCode, let message):
            if let message, !message.isEmpty {
                return "GitHub 返回错误（HTTP \(statusCode)）：\(message)"
            }
            return "GitHub 返回异常状态码（HTTP \(statusCode)）。"
        case .rateLimited(let resetDate):
            if let resetDate {
                let formatter = DateFormatter()
                formatter.dateFormat = "HH:mm"
                return "已达到 GitHub API 请求频率限制，请在 \(formatter.string(from: resetDate)) 后重试。"
            }
            return "已达到 GitHub API 请求频率限制，请稍后重试。"
        case .noPublishedRelease:
            return "GitHub 上暂未找到已发布的正式版本。"
        case .invalidResponse(let detail):
            return "无法解析更新信息：\(detail)"
        }
    }
}

public struct AppUpdateService: Sendable {
    public static let defaultOwner = "nocmt"
    public static let defaultRepo = "ThingsReminders"
    public static let releasesPageURL = URL(string: "https://github.com/\(defaultOwner)/\(defaultRepo)/releases")!
    public static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/\(defaultOwner)/\(defaultRepo)/releases/latest")!

    public typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let apiURL: URL
    private let dataLoader: DataLoader

    public init(
        apiURL: URL = AppUpdateService.latestReleaseAPIURL,
        dataLoader: @escaping DataLoader = AppUpdateService.defaultDataLoader
    ) {
        self.apiURL = apiURL
        self.dataLoader = dataLoader
    }

    public static let defaultDataLoader: DataLoader = { request in
        try await URLSession.shared.data(for: request)
    }

    public static func isNewer(remoteVersion: String, than currentVersion: String) -> Bool {
        guard let remote = SemanticVersion(remoteVersion),
              let current = SemanticVersion(currentVersion) else {
            return false
        }
        return remote > current
    }

    private struct GitHubAssetPayload: Decodable {
        let name: String
        let browserDownloadURL: URL
        let size: Int64?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    private struct GitHubReleasePayload: Decodable {
        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: URL
        let draft: Bool?
        let prerelease: Bool?
        let publishedAt: String?
        let assets: [GitHubAssetPayload]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case draft
            case prerelease
            case publishedAt = "published_at"
            case assets
        }
    }

    private struct GitHubErrorPayload: Decodable {
        let message: String?
    }

    public static func decodeRelease(from data: Data) throws -> AppReleaseInfo {
        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw AppUpdateError.invalidResponse(error.localizedDescription)
        }

        if payload.draft == true || payload.prerelease == true {
            throw AppUpdateError.noPublishedRelease
        }

        let trimmedTag = payload.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parsedVersion = SemanticVersion(trimmedTag) ?? SemanticVersion(trimmedName)
        guard let semVer = parsedVersion else {
            throw AppUpdateError.invalidResponse("发布标签「\(trimmedTag)」不是有效的语义化版本号。")
        }

        let dmgAssets = (payload.assets ?? []).filter {
            $0.name.lowercased().hasSuffix(".dmg")
        }
        let chosenAsset = dmgAssets.first(where: { $0.name.lowercased().contains("thingsreminders") })
            ?? dmgAssets.first

        let publishedDate: Date? = payload.publishedAt.flatMap { parseISO8601Date($0) }
        let displayTitle = trimmedName.isEmpty ? trimmedTag : trimmedName
        let notes = payload.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return AppReleaseInfo(
            version: semVer.description,
            tagName: trimmedTag.isEmpty ? "v\(semVer.description)" : trimmedTag,
            title: displayTitle,
            releaseNotes: notes,
            htmlURL: payload.htmlURL,
            dmgDownloadURL: chosenAsset?.browserDownloadURL,
            dmgFileName: chosenAsset?.name,
            dmgSizeBytes: chosenAsset?.size,
            publishedAt: publishedDate
        )
    }

    public func fetchLatestRelease(currentVersion: String) async throws -> AppReleaseInfo {
        var request = URLRequest(
            url: apiURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ThingsReminders/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await dataLoader(request)
        } catch let urlError as URLError {
            throw AppUpdateError.networkError(friendlyMessage(for: urlError))
        } catch {
            throw AppUpdateError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse("收到了非 HTTP 响应。")
        }

        switch http.statusCode {
        case 200...299:
            return try Self.decodeRelease(from: data)
        case 404:
            throw AppUpdateError.noPublishedRelease
        case 403, 429:
            let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            if http.statusCode == 429 || remaining == "0" {
                let resetDate = http.value(forHTTPHeaderField: "X-RateLimit-Reset")
                    .flatMap(TimeInterval.init)
                    .map(Date.init(timeIntervalSince1970:))
                throw AppUpdateError.rateLimited(resetDate: resetDate)
            }
            let apiMessage = try? JSONDecoder().decode(GitHubErrorPayload.self, from: data).message
            throw AppUpdateError.httpError(statusCode: http.statusCode, message: apiMessage)
        default:
            let apiMessage = try? JSONDecoder().decode(GitHubErrorPayload.self, from: data).message
            throw AppUpdateError.httpError(statusCode: http.statusCode, message: apiMessage)
        }
    }

    public func checkForUpdates(currentVersion: String, now: Date = Date()) async -> UpdateCheckState {
        let trimmedCurrent = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let currentSemVer = SemanticVersion(trimmedCurrent) else {
            return .failed(
                currentVersion: currentVersion,
                message: AppUpdateError.invalidCurrentVersion(currentVersion).localizedDescription
            )
        }
        let normalizedCurrent = currentSemVer.description

        do {
            let release = try await fetchLatestRelease(currentVersion: normalizedCurrent)
            if let remoteSemVer = SemanticVersion(release.version), remoteSemVer > currentSemVer {
                return .updateAvailable(
                    currentVersion: normalizedCurrent,
                    release: release,
                    checkedAt: now
                )
            }
            return .upToDate(
                currentVersion: normalizedCurrent,
                latestVersion: release.version,
                checkedAt: now
            )
        } catch let error as AppUpdateError {
            return .failed(
                currentVersion: normalizedCurrent,
                message: error.localizedDescription
            )
        } catch {
            return .failed(
                currentVersion: normalizedCurrent,
                message: error.localizedDescription
            )
        }
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    private func friendlyMessage(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet:
            return "当前未连接到互联网。"
        case .timedOut:
            return "请求 GitHub 超时，请检查网络或代理设置。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "无法连接到 api.github.com，请检查网络环境。"
        default:
            return error.localizedDescription
        }
    }
}
