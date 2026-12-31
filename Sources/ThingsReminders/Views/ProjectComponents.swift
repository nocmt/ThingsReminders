import AppKit
import SwiftUI
import ThingsRemindersCore

struct ProjectHeaderTitleField: View {
    let projectList: ReminderList
    let onCommit: (String) -> Void

    @State private var draft: String
    @State private var isEditing = false

    init(projectList: ReminderList, onCommit: @escaping (String) -> Void) {
        self.projectList = projectList
        self.onCommit = onCommit
        _draft = State(initialValue: projectList.displayTitle)
    }

    var body: some View {
        Group {
            if isEditing && projectList.allowsContentModifications {
                IMEAwareTextField(
                    text: $draft,
                    placeholder: "清单名称",
                    font: .systemFont(ofSize: 19, weight: .bold),
                    autoFocus: true,
                    selectAllOnFocus: true,
                    onSubmit: commit,
                    onCancel: { isEditing = false },
                    onEndEditing: commit
                )
            } else {
                Text(projectList.displayTitle)
                    .font(.system(size: 19, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(Rectangle())
                    .onTapGesture { startEditing() }
                    .accessibilityAction(named: "重命名") { startEditing() }
            }
        }
        .onChange(of: projectList.displayTitle) { _, newValue in
            draft = newValue
        }
    }

    private func startEditing() {
        guard projectList.allowsContentModifications else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        draft = projectList.displayTitle
        isEditing = true
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != projectList.displayTitle else {
            draft = projectList.displayTitle
            return
        }
        onCommit(trimmed)
    }
}
