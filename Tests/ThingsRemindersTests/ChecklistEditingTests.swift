import Foundation
import Testing
@testable import ThingsRemindersCore

struct ChecklistEditingTests {
    @Test func reorderingMovesItemAfterTargetAndPreservesState() {
        let first = ChecklistItem(title: "第一项", isCompleted: true)
        let second = ChecklistItem(title: "第二项")
        let third = ChecklistItem(title: "第三项")

        let movedDown = ChecklistItem.reordering([first, second, third], moving: first.id, after: third.id)
        #expect(movedDown.map(\.title) == ["第二项", "第三项", "第一项"])
        #expect(movedDown.last?.isCompleted == true)

        let movedUp = ChecklistItem.reordering([first, second, third], moving: third.id, after: first.id)
        #expect(movedUp.map(\.title) == ["第一项", "第三项", "第二项"])
    }

    @Test func reorderingIgnoresInvalidOrNoOpMoves() {
        let first = ChecklistItem(title: "第一项")
        let second = ChecklistItem(title: "第二项")
        let original = [first, second]

        #expect(ChecklistItem.reordering(original, moving: first.id, after: first.id) == original)
        #expect(ChecklistItem.reordering(original, moving: UUID(), after: second.id) == original)
        #expect(ChecklistItem.reordering(original, moving: first.id, after: UUID()) == original)
    }
}
