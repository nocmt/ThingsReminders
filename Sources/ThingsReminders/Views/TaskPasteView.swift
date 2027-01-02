import SwiftUI
import ThingsRemindersCore

struct TaskPasteView: View {
    @Bindable var state: AppState
    let plan: TaskPaste
    @State var location: TaskLocation
    @State private var excluded = Set<Int>()
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("批量添加任务").font(.title2.bold())
                Spacer()
                Button("取消") { state.taskPaste = nil }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(plan.rows) { row in
                        Toggle(isOn: Binding(get: { !excluded.contains(row.id) }, set: { enabled in
                            for child in plan.rows[row.id...].dropFirst().prefix(while: { $0.depth > row.depth }) {
                                if enabled { excluded.remove(child.id) } else { excluded.insert(child.id) }
                            }
                            if enabled { excluded.remove(row.id) } else { excluded.insert(row.id) }
                        })) {
                            HStack {
                                Text(row.recognition?.title ?? row.title).strikethrough(row.completed).lineLimit(2)
                                Spacer()
                                if let match = row.recognition {
                                    Text(match.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(row.parent.map(excluded.contains) ?? false)
                        .padding(.leading, CGFloat(min(row.depth, 8)) * 18)
                    }
                }.padding(12)
            }.frame(height: min(360, max(120, CGFloat(plan.rows.count) * 35)))
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            Picker("清单", selection: $location) {
                Text(state.locationTitle(plan.location)).tag(plan.location)
                ForEach(state.lists.filter { $0.allowsContentModifications && !$0.isArchived && state.taskLocation(for: $0.id) != plan.location }) { list in
                    Text(list.qualifiedDisplayTitle).tag(state.taskLocation(for: list.id))
                }
            }
            Divider()
            HStack {
                Button("作为单个任务添加") {
                    saving = true
                    Task {
                        if await state.addInlineTask(plan.text, recognize: false, location: location) { state.taskPaste = nil }
                        saving = false
                    }
                }.buttonStyle(.plain)
                Spacer()
                Button("创建 \(plan.rows.count - excluded.count) 项") {
                    saving = true
                    Task {
                        await state.insertPaste(plan, location: location, excluding: excluded)
                        state.taskPaste = nil
                    }
                }.disabled(excluded.count == plan.rows.count).keyboardShortcut(.defaultAction)
            }
        }.disabled(saving).interactiveDismissDisabled(saving).padding(24).frame(width: 510)
        .background(ThingsTheme.canvasBackground)
        .dismissOnOutsideClick(when: !saving)
    }
}
