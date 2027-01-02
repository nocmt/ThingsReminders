import Foundation
import Testing
@testable import ThingsRemindersCore

@Suite("AppUpdateService Tests")
struct AppUpdateServiceTests {
    @Test func updateLinksPointToPublishedFork() {
        #expect(AppUpdateService.latestReleaseAPIURL.absoluteString == "https://api.github.com/repos/nocmt/ThingsReminders/releases/latest")
        #expect(AppUpdateService.releasesPageURL.absoluteString == "https://github.com/nocmt/ThingsReminders/releases")
    }

    @Test("SemanticVersion parses common and prefixed formats")
    func parsesSemanticVersions() {
        #expect(SemanticVersion("1.0.0") == SemanticVersion(major: 1, minor: 0, patch: 0))
        #expect(SemanticVersion("v1.2.3") == SemanticVersion(major: 1, minor: 2, patch: 3))
        #expect(SemanticVersion("V2.4") == SemanticVersion(major: 2, minor: 4, patch: 0))
        #expect(SemanticVersion(" 1.0.1+build.42 \n") == SemanticVersion(major: 1, minor: 0, patch: 1))
        #expect(SemanticVersion("1.2.3-beta.2") == SemanticVersion(major: 1, minor: 2, patch: 3, prerelease: ["beta", "2"]))

        #expect(SemanticVersion("") == nil)
        #expect(SemanticVersion("v") == nil)
        #expect(SemanticVersion("1") == nil)
        #expect(SemanticVersion("1.2.3.4") == nil)
        #expect(SemanticVersion("1.2.x") == nil)
        #expect(SemanticVersion("1.2.3-") == nil)
        #expect(SemanticVersion("1.2.3-beta..1") == nil)
    }

    @Test("SemanticVersion orders numeric and prerelease versions accurately")
    func ordersSemanticVersions() {
        let sortedInput = [
            "2.0.0",
            "1.0.10",
            "1.0.1",
            "1.1.0",
            "1.0.1-beta.10",
            "1.0.1-alpha.1",
            "1.0.1-beta.2",
            "1.0.0",
        ]
        let sorted = sortedInput.compactMap(SemanticVersion.init).sorted().map(\.description)
        #expect(sorted == [
            "1.0.0",
            "1.0.1-alpha.1",
            "1.0.1-beta.2",
            "1.0.1-beta.10",
            "1.0.1",
            "1.0.10",
            "1.1.0",
            "2.0.0",
        ])
    }

    @Test("decodeRelease extracts dmg asset, metadata, and date")
    func decodesReleaseWithDmg() throws {
        let json = """
        {
          "tag_name": "v1.2.0",
          "name": "ThingsReminders v1.2.0",
          "body": "新增更新检测 https://github.com/wudanyang6/ThingsReminders",
          "html_url": "https://github.com/wudanyang6/ThingsReminders/releases/tag/v1.2.0",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-30T10:20:30Z",
          "assets": [
            {
              "name": "checksums.txt",
              "browser_download_url": "https://example.com/checksums.txt",
              "size": 128
            },
            {
              "name": "ThingsReminders-1.2.0.dmg",
              "browser_download_url": "https://github.com/wudanyang6/ThingsReminders/releases/download/v1.2.0/ThingsReminders-1.2.0.dmg",
              "size": 3145728
            }
          ]
        }
        """

        let release = try AppUpdateService.decodeRelease(from: Data(json.utf8))
        #expect(release.version == "1.2.0")
        #expect(release.tagName == "v1.2.0")
        #expect(release.title == "ThingsReminders v1.2.0")
        #expect(release.dmgFileName == "ThingsReminders-1.2.0.dmg")
        #expect(release.dmgSizeBytes == 3_145_728)
        #expect(release.dmgDownloadURL?.lastPathComponent == "ThingsReminders-1.2.0.dmg")
        #expect(release.publishedAt != nil)
    }

    @Test("decodeRelease allows missing dmg and rejects draft or prerelease")
    func decodesMissingDmgAndRejectsDraftOrPrerelease() throws {
        let noAssetJSON = """
        {
          "tag_name": "v1.0.5",
          "name": "",
          "body": null,
          "html_url": "https://github.com/wudanyang6/ThingsReminders/releases/tag/v1.0.5",
          "draft": false,
          "prerelease": false,
          "assets": []
        }
        """
        let release = try AppUpdateService.decodeRelease(from: Data(noAssetJSON.utf8))
        #expect(release.version == "1.0.5")
        #expect(release.title == "v1.0.5")
        #expect(release.dmgDownloadURL == nil)
        #expect(release.releaseNotes.isEmpty)

        let draftJSON = """
        {
          "tag_name": "v2.0.0",
          "html_url": "https://github.com/wudanyang6/ThingsReminders/releases/tag/v2.0.0",
          "draft": true,
          "prerelease": false
        }
        """
        #expect(throws: AppUpdateError.noPublishedRelease) {
            try AppUpdateService.decodeRelease(from: Data(draftJSON.utf8))
        }

        let prereleaseJSON = """
        {
          "tag_name": "v2.0.0-beta.1",
          "html_url": "https://github.com/wudanyang6/ThingsReminders/releases/tag/v2.0.0-beta.1",
          "draft": false,
          "prerelease": true
        }
        """
        #expect(throws: AppUpdateError.noPublishedRelease) {
            try AppUpdateService.decodeRelease(from: Data(prereleaseJSON.utf8))
        }
    }

    @Test("checkForUpdates reports updateAvailable, upToDate, and failures")
    func checksUpdatesWithMockLoader() async {
        let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
        let releaseJSON = """
        {
          "tag_name": "v1.1.0",
          "name": "v1.1.0",
          "body": "修复若干问题",
          "html_url": "https://github.com/wudanyang6/ThingsReminders/releases/tag/v1.1.0",
          "draft": false,
          "prerelease": false,
          "assets": []
        }
        """
        let okResponse = HTTPURLResponse(
            url: AppUpdateService.latestReleaseAPIURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!

        let availableService = AppUpdateService { _ in
            (Data(releaseJSON.utf8), okResponse)
        }
        let availableState = await availableService.checkForUpdates(currentVersion: "1.0.0", now: fixedDate)
        if case .updateAvailable(let current, let release, let checkedAt) = availableState {
            #expect(current == "1.0.0")
            #expect(release.version == "1.1.0")
            #expect(checkedAt == fixedDate)
        } else {
            Issue.record("Expected updateAvailable, got \(availableState)")
        }

        let equalState = await availableService.checkForUpdates(currentVersion: "1.1.0", now: fixedDate)
        #expect(equalState == .upToDate(currentVersion: "1.1.0", latestVersion: "1.1.0", checkedAt: fixedDate))

        let aheadState = await availableService.checkForUpdates(currentVersion: "1.2.0", now: fixedDate)
        #expect(aheadState == .upToDate(currentVersion: "1.2.0", latestVersion: "1.1.0", checkedAt: fixedDate))

        let notFoundService = AppUpdateService { _ in
            let response = HTTPURLResponse(
                url: AppUpdateService.latestReleaseAPIURL,
                statusCode: 404,
                httpVersion: nil,
                headerFields: nil
            )!
            return (Data(), response)
        }
        let notFoundState = await notFoundService.checkForUpdates(currentVersion: "1.0.0", now: fixedDate)
        if case .failed(let current, let message) = notFoundState {
            #expect(current == "1.0.0")
            #expect(message.contains("暂未找到"))
        } else {
            Issue.record("Expected failed on 404, got \(notFoundState)")
        }

        let rateLimitedService = AppUpdateService { _ in
            let response = HTTPURLResponse(
                url: AppUpdateService.latestReleaseAPIURL,
                statusCode: 403,
                httpVersion: nil,
                headerFields: [
                    "X-RateLimit-Remaining": "0",
                    "X-RateLimit-Reset": "1800003600",
                ]
            )!
            return (Data(), response)
        }
        let rateLimitedState = await rateLimitedService.checkForUpdates(currentVersion: "1.0.0", now: fixedDate)
        if case .failed(_, let message) = rateLimitedState {
            #expect(message.contains("频率限制"))
        } else {
            Issue.record("Expected failed on rate limit, got \(rateLimitedState)")
        }

        let offlineService = AppUpdateService { _ in
            throw URLError(.notConnectedToInternet)
        }
        let offlineState = await offlineService.checkForUpdates(currentVersion: "1.0.0", now: fixedDate)
        if case .failed(_, let message) = offlineState {
            #expect(message.contains("互联网"))
        } else {
            Issue.record("Expected failed on network error, got \(offlineState)")
        }
    }

    @Test("SharedAppBridge hides dismissed banner version until a newer release arrives")
    @MainActor
    func bannerDismissalTracksVersion() {
        let bridge = SharedAppBridge()
        let v101 = AppReleaseInfo(
            version: "1.0.1",
            tagName: "v1.0.1",
            title: "v1.0.1",
            releaseNotes: "",
            htmlURL: URL(string: "https://github.com/wudanyang6/ThingsReminders/releases/tag/v1.0.1")!
        )
        let v102 = AppReleaseInfo(
            version: "1.0.2",
            tagName: "v1.0.2",
            title: "v1.0.2",
            releaseNotes: "",
            htmlURL: URL(string: "https://github.com/wudanyang6/ThingsReminders/releases/tag/v1.0.2")!
        )

        #expect(bridge.visibleUpdateBannerRelease == nil)

        bridge.updateState = .updateAvailable(currentVersion: "1.0.0", release: v101, checkedAt: Date())
        #expect(bridge.visibleUpdateBannerRelease == v101)

        bridge.dismissedUpdateBannerVersion = "1.0.1"
        #expect(bridge.visibleUpdateBannerRelease == nil)

        bridge.updateState = .updateAvailable(currentVersion: "1.0.0", release: v102, checkedAt: Date())
        #expect(bridge.visibleUpdateBannerRelease == v102)
    }
}
