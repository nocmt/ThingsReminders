import Foundation
import Testing
@testable import ThingsRemindersCore

struct MarkdownOutlineTests {
    @Test func parsesNestedHeadingsAndContent() throws {
        let document = MarkdownOutline.parse("""
        前言

        # 项目计划

        第一段

        ## 阶段一

        任务说明

        ### 细节

        具体步骤

        ## 阶段二

        后续内容
        """)

        #expect(document.preamble == "前言")
        #expect(document.nodes.count == 1)
        let root = try #require(document.nodes.first)
        #expect(root.title == "项目计划")
        #expect(root.content == "第一段")
        #expect(root.children.map(\.title) == ["阶段一", "阶段二"])
        #expect(root.children.first?.content == "任务说明")
        #expect(root.children.first?.children.first?.title == "细节")
        #expect(root.children.first?.children.first?.content == "具体步骤")
    }

    @Test func ignoresNonHeadingHashesAndPlainText() {
        let document = MarkdownOutline.parse("没有标题\n#不是标题\n####### 也不是")
        #expect(document.nodes.isEmpty)
        #expect(document.preamble == "没有标题\n#不是标题\n####### 也不是")
    }
}

struct MarkdownToolbarFormattingTests {
    @Test func highlightAndHeadingActionsProduceExpectedMarkdown() {
        let highlighted = MarkdownFormatter.wrapSelection(
            text: "重点内容",
            selectedRange: NSRange(location: 0, length: 4),
            prefix: "==",
            suffix: "=="
        )
        #expect(highlighted.text == "==重点内容==")
        #expect(highlighted.selectedRange == NSRange(location: 2, length: 4))

        let heading = MarkdownFormatter.toggleLinePrefix(
            text: "阶段计划",
            selectedRange: NSRange(location: 4, length: 0),
            prefix: "## "
        )
        #expect(heading.text == "## 阶段计划")
        #expect(heading.selectedRange == NSRange(location: 7, length: 0))
    }
}
