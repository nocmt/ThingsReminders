import Foundation
import Testing
@testable import ThingsRemindersCore

@Suite("NotesCodec Tests")
struct NotesCodecTests {
    @Test func plainNotesRoundTrip() {
        let parsed = NotesCodec.parse("打电话给设计师确认终稿")
        #expect(parsed.body == "打电话给设计师确认终稿")
        #expect(parsed.checklist.isEmpty)
        #expect(parsed.tags.isEmpty)

        let encoded = NotesCodec.encode(body: parsed.body, checklist: [], tags: [])
        #expect(encoded == "打电话给设计师确认终稿")
    }

    @Test func emptyNotesEncodesToNil() {
        #expect(NotesCodec.encode(body: "   \n  ", checklist: [], tags: []) == nil)
        let parsed = NotesCodec.parse(nil)
        #expect(parsed == ParsedNotes())
    }

    @Test func checklistAndTagsParseAndEncode() {
        let raw = """
        准备季度汇报材料

        - [ ] 整理数据图表
        - [x] 核对财务口径

        #工作 #Q4 #someday
        """
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.body == "准备季度汇报材料")
        #expect(parsed.checklist.count == 2)
        #expect(parsed.checklist[0].title == "整理数据图表")
        #expect(!parsed.checklist[0].isCompleted)
        #expect(parsed.checklist[1].title == "核对财务口径")
        #expect(parsed.checklist[1].isCompleted)
        #expect(parsed.tags == ["工作", "Q4", "someday"])

        let reencoded = NotesCodec.encode(
            body: parsed.body,
            checklist: parsed.checklist,
            tags: parsed.tags
        )
        #expect(
            reencoded == """
            准备季度汇报材料

            - [ ] 整理数据图表
            - [x] 核对财务口径

            #工作 #Q4 #someday
            """
        )
    }

    @Test func ignoresURLFragmentsAndHexColors() {
        let raw = """
        参考文档 https://example.com/guide#installation
        主题色 #509CFF #1A2B3C4D
        #真实标签
        """
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.tags == ["真实标签"])
        #expect(parsed.body.contains("https://example.com/guide#installation"))
    }

    @Test func inlineTagExtractionPreservesProse() {
        let raw = "周五前发邮件给产品组 #高 #沟通"
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.body == "周五前发邮件给产品组 #高 #沟通")
        #expect(parsed.tags == ["高", "沟通"])
    }

    @Test func normalizeTagsDeduplicatesCaseInsensitively() {
        let normalized = NotesCodec.normalizeTags(["#Work", "work", "  #某天  ", "my tag", ""])
        #expect(normalized == ["Work", "某天", "my-tag"])
    }

    @Test func legacyProjectAndHeadingMarkersAreStrippedCleanly() {
        let legacyProjectRaw = """
        季度发布目标

        [project:proj1234]
        [headings:准备阶段|上线收尾]
        """
        let legacyProjectParsed = NotesCodec.parse(legacyProjectRaw)
        #expect(legacyProjectParsed.body == "季度发布目标")
        #expect(!legacyProjectParsed.body.contains("[project:"))
        #expect(!legacyProjectParsed.body.contains("[headings:"))

        let legacyChildRaw = """
        写发布说明

        - [x] 检查截图

        #重要

        [in:proj1234]
        [heading:上线收尾]
        """
        let legacyChildParsed = NotesCodec.parse(legacyChildRaw)
        #expect(legacyChildParsed.body == "写发布说明")
        #expect(legacyChildParsed.checklist.count == 1)
        #expect(legacyChildParsed.tags == ["重要"])
        #expect(!legacyChildParsed.body.contains("[in:"))
        #expect(!legacyChildParsed.body.contains("[heading:"))

        // Re-encoding stripped notes must not emit any legacy markers
        let reencoded = NotesCodec.encode(
            body: legacyChildParsed.body,
            checklist: legacyChildParsed.checklist,
            tags: legacyChildParsed.tags
        )
        #expect(reencoded?.contains("[project:") == false)
        #expect(reencoded?.contains("[headings:") == false)
        #expect(reencoded?.contains("[in:") == false)
        #expect(reencoded?.contains("[heading:") == false)

        let plain = NotesCodec.encode(body: "买牛奶", checklist: [], tags: [])
        #expect(plain == "买牛奶")
    }

    @Test func inlineTagsAreNotDuplicatedOnEncode() {
        let encoded = NotesCodec.encode(
            body: "周五评审 #Work #设计",
            checklist: [],
            tags: ["work", "设计", "额外标签"]
        )
        #expect(encoded == "周五评审 #Work #设计\n\n#额外标签")

        let onlyInline = NotesCodec.encode(
            body: "检查 PR #review",
            checklist: [],
            tags: ["REVIEW", "review"]
        )
        #expect(onlyInline == "检查 PR #review")
    }

    @Test func numericTagsPreservedWhileHexColorsIgnored() {
        let raw = "编号 #123456 日期 #20261228 颜色 #509CFF #abcdef #1A2B3C4D #ABCDEF12"
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.tags == ["123456", "20261228"])
    }

    @Test func deadlineDateRoundTripAndInvalidValueIgnored() {
        let tz = TimeZone(secondsFromGMT: 8 * 3600)!
        let date = NotesCodec.parseDeadlineDate("2026-12-31", timeZone: tz)!
        let formatted = NotesCodec.formatDeadlineDate(date, timeZone: tz)
        #expect(formatted == "2026-12-31")
        #expect(NotesCodec.parseDeadlineDate("2026-02-30", timeZone: tz) == nil)

        let raw = """
        提交年度报告

        - [ ] 导出 PDF

        [deadline:2026-12-31]

        #汇报
        """
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.body == "提交年度报告")
        #expect(parsed.checklist.count == 1)
        #expect(parsed.tags == ["汇报"])
        #expect(parsed.deadlineDate.map { NotesCodec.formatDeadlineDate($0) } == "2026-12-31")

        let reencoded = NotesCodec.encode(
            body: parsed.body,
            checklist: parsed.checklist,
            tags: parsed.tags,
            deadlineDate: parsed.deadlineDate
        )
        #expect(reencoded?.contains("[deadline:2026-12-31]") == true)
        #expect(NotesCodec.parse(reencoded).deadlineDate.map { NotesCodec.formatDeadlineDate($0) } == "2026-12-31")
    }

    @Test func crlfAndAsteriskChecklistAndEmojiBeforeTag() {
        let raw = "正文说明\r\n* [ ] 第一步\r\n* [X] 第二步\r\n🚀 🎉 #发布 #2026\r\n🔥 #独立标签"
        let parsed = NotesCodec.parse(raw)
        #expect(parsed.checklist.count == 2)
        #expect(parsed.checklist[0].title == "第一步")
        #expect(!parsed.checklist[0].isCompleted)
        #expect(parsed.checklist[1].title == "第二步")
        #expect(parsed.checklist[1].isCompleted)
        #expect(parsed.tags == ["发布", "2026", "独立标签"])
        #expect(parsed.body.contains("🚀 🎉 #发布 #2026"))
        #expect(parsed.body.contains("🔥 #独立标签"))
    }

    @Test func removingTagFromBodyPreservesURLsHexAndCollapsesBlankLines() {
        let body = """
        查看 https://example.com/doc#work 和颜色 #ABCDEF

        #work
        #WORK

        保留内容 #Work   与   #keep
          缩进 #work 结尾
        """
        let updated = NotesCodec.removingTag("work", fromBody: body)
        #expect(updated.contains("https://example.com/doc#work"))
        #expect(updated.contains("#ABCDEF"))
        #expect(updated.contains("保留内容 与 #keep"))
        #expect(updated.contains("  缩进 结尾"))
        #expect(!updated.contains("\n\n\n"))
        #expect(!NotesCodec.parse(updated).tags.contains(where: { $0.caseInsensitiveCompare("work") == .orderedSame }))
    }

    @Test func renamingTagInBodyPreservesURLsAndHex() {
        let body = "链接 https://example.com/#old 颜色 #509CFF\n任务 #old 和 #OLD 和 #older"
        let renamed = NotesCodec.renamingTag("old", to: "newTag", inBody: body)
        #expect(renamed.contains("https://example.com/#old"))
        #expect(renamed.contains("#509CFF"))
        #expect(renamed.contains("任务 #newTag 和 #newTag 和 #older"))
    }

    @Test func notesLinkDetectorFindsURLsMarkdownEmailsAndAvoidsFilenameFalsePositives() {
        let sample = """
        看这里：https://github.com/wudanyang6/ThingsReminders，谢谢
        旧链接 http://example.com/path?a=1&b=2!
        维基 https://en.wikipedia.org/wiki/Swift_(programming_language)
        官网 www.example.com/docs）
        邮箱 user@example.com 和 mailto:help@example.org
        Markdown [项目主页](https://github.com/wudanyang6/ThingsReminders/releases)
        忽略文件 AppState.swift README.md build.sh script.py
        """

        let links = NotesLinkDetector.detectLinks(in: sample)
        let urls = links.map(\.url.absoluteString)
        #expect(urls == [
            "https://github.com/wudanyang6/ThingsReminders",
            "http://example.com/path?a=1&b=2",
            "https://en.wikipedia.org/wiki/Swift_(programming_language)",
            "https://www.example.com/docs",
            "mailto:user@example.com",
            "mailto:help@example.org",
            "https://github.com/wudanyang6/ThingsReminders/releases",
        ])

        // Ensure Markdown link doesn't duplicate inner URL
        #expect(links.filter { $0.url.absoluteString.contains("/releases") }.count == 1)
        #expect(links.first { $0.url.absoluteString.contains("/releases") }?.displayText == "项目主页")

        // Ensure filenames were not turned into links
        #expect(!urls.contains { $0.lowercased().contains("appstate.swift") || $0.lowercased().contains("readme.md") || $0.lowercased().contains("build.sh") || $0.lowercased().contains("script.py") })

        // Ensure AttributedString carries link attributes
        let attributed = NotesLinkDetector.attributedString(from: sample)
        var attributedLinks: [String] = []
        for run in attributed.runs {
            if let link = run.link {
                attributedLinks.append(link.absoluteString)
            }
        }
        #expect(attributedLinks == urls)
    }
}
