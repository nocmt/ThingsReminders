import AppKit
import SwiftUI
import ThingsRemindersCore

struct ProjectHeaderTitleField: View {
    let projectList: ReminderList
    let onCommit: (String) -> Void

    @State private var draft: String

    init(projectList: ReminderList, onCommit: @escaping (String) -> Void) {
        self.projectList = projectList
        self.onCommit = onCommit
        _draft = State(initialValue: projectList.displayTitle)
    }

    var body: some View {
        IMEAwareTextField(
            text: $draft,
            placeholder: "清单名称",
            font: .systemFont(ofSize: 19, weight: .bold),
            isEnabled: projectList.allowsContentModifications,
            onSubmit: commit,
            onCancel: {
                draft = projectList.displayTitle
            },
            onEndEditing: commit
        )
        .onChange(of: projectList.displayTitle) { _, newValue in
            draft = newValue
        }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != projectList.displayTitle else {
            draft = projectList.displayTitle
            return
        }
        onCommit(trimmed)
    }
}
