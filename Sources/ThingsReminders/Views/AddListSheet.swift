import SwiftUI
import ThingsRemindersCore

struct AddListSheet: View {
    private enum Parent: Hashable {
        case root, standalone, list(String)
    }

    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var parent: Parent
    @State private var color = "#4C74F5"
    @State private var saving = false
    @State private var failure: String?

    init(state: AppState, parent: String? = nil, standalone: Bool = false, name: String = "") {
        self.state = state
        _parent = State(initialValue: parent.map(Parent.list) ?? (standalone ? .standalone : .root))
        _name = State(initialValue: name)
    }

    private var parentName: String? {
        if case .list(let name) = parent { return name }
        return nil
    }
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var title: String { parentName == nil ? "添加清单" : "添加分组" }
    private let palette = ["#4C74F5", "#FF635D", "#FF9D36", "#EDBE21", "#78C242", "#27B89A", "#46A8F9", "#8F76ED", "#ED72A2"]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.bottom, 26)
                HStack(spacing: 9) {
                    Image(systemName: parentName == nil ? "folder" : "line.3.horizontal").foregroundStyle(.secondary)
                    IMEAwareTextField(text: $name, placeholder: "名称", font: .systemFont(ofSize: 15),
                                      autoFocus: true, onSubmit: save, onCancel: { if !saving { dismiss() } })
                }
                .padding(.horizontal, 12).frame(height: 42)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(ThingsTheme.accentBlue, lineWidth: 1.2))
                Text(parentName == nil ? "清单颜色" : "分组颜色").foregroundStyle(.secondary).padding(.top, 23)
                HStack {
                    ForEach(palette, id: \.self) { hex in
                        Button { color = hex } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 21, height: 21)
                                .overlay { if color == hex { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) } }
                                .frame(width: 30, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("颜色 " + hex)
                        .accessibilityAddTraits(color == hex ? .isSelected : [])
                    }
                }
                .padding(.top, 6)
                HStack {
                    Text("上级清单").foregroundStyle(.secondary)
                    Spacer()
                    Picker("上级清单", selection: $parent) {
                        Text("无（顶层清单）").tag(Parent.root)
                        ForEach(state.areaGroups) { area in
                            Text(area.name).tag(Parent.list(area.name)).disabled(!area.allowsContentModifications)
                        }
                        if parent == .standalone || !state.standaloneProjects.isEmpty {
                            Divider()
                            Text("独立清单").tag(Parent.standalone)
                        }
                    }
                    .labelsHidden().frame(width: 210).controlSize(.large)
                }
                .padding(.top, 20)
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.callout).lineLimit(2).padding(.top, 14)
                }
                Spacer()
                HStack(spacing: 12) {
                    Spacer()
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("保存", action: save)
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(clean.isEmpty || saving)
                }
                .controlSize(.large)
            }
            .font(.system(size: 14))
            .padding(26).frame(width: 392)
            .disabled(saving)
            preview
        }
        .frame(width: 724, height: 386)
        .background(ThingsTheme.canvasBackground)
        .interactiveDismissDisabled(saving)
        .dismissOnOutsideClick(when: !saving && name.isEmpty)
        .onChange(of: name) { failure = nil }
        .onChange(of: parent) { failure = nil }
    }

    private var preview: some View {
        let label = clean.isEmpty ? "名称" : clean
        let tint = Color(hex: color)
        let folderTint = parentName.flatMap { state.areaGroup(named: $0) }.map { Color(hex: $0.colorHex) } ?? tint
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: parent == .standalone ? "line.3.horizontal" : "folder")
                    .font(.system(size: 18)).foregroundStyle(folderTint)
                Text(parentName ?? label).font(.headline).lineLimit(1)
                Spacer()
            }
            if parentName != nil {
                HStack {
                    Image(systemName: "line.3.horizontal")
                    Text(label).lineLimit(1)
                    Spacer()
                    Circle().fill(tint).frame(width: 8, height: 8)
                }
                .padding(10).background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }
            Divider()
            ForEach([0.72, 0.48, 0.8, 0.6], id: \.self) { width in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).stroke(tint.opacity(0.8)).frame(width: 14, height: 14)
                    Capsule().fill(Color.secondary.opacity(0.13)).frame(width: 200 * width, height: 9)
                }
            }
        }
        .padding(24)
        .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
        .padding(25)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThingsTheme.accentBlue.opacity(0.055))
        .accessibilityHidden(true)
    }

    private func save() {
        guard !saving, !clean.isEmpty else { return }
        saving = true
        Task {
            defer { saving = false }
            if await state.addWorkspaceList(name: clean, parent: parentName, colorHex: color, standalone: parent == .standalone) {
                dismiss()
            } else {
                failure = state.errorMessage ?? "无法保存清单"
            }
        }
    }
}
