import SwiftUI
import ThingsRemindersCore

struct ShortcutsHelpSheet: View {
    @Environment(\.dismiss) private var dismiss
    let bridge: SharedAppBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("常用快捷键")
                .font(.system(size: 18, weight: .semibold))
                .padding(.bottom, 14)

            shortcut("新建任务", "⌘ N")
            shortcut("搜索", "⌘ F")
            shortcut("编辑选中任务", "Return")
            shortcut("完成或重新打开", "⌘ K")
            shortcut("删除选中任务", "Delete")
            Divider().padding(.vertical, 10)

            HStack {
                Text("全局快速录入")
                Spacer()
                Menu {
                    ForEach(GlobalQuickEntryHotkey.allCases) { option in
                        Button {
                            bridge.setGlobalQuickEntryHotkey(option)
                        } label: {
                            if bridge.globalQuickEntryHotkey == option {
                                Label(option.menuTitle, systemImage: "checkmark")
                            } else {
                                Text(option.menuTitle)
                            }
                        }
                    }
                } label: {
                    Text(bridge.globalQuickEntryHotkey.displayShortcut)
                }
                .fixedSize()
                .accessibilityLabel("全局快速录入快捷键")
            }
            .frame(height: 38)
            if let error = bridge.globalQuickEntryRegistrationError ?? bridge.preferencesError {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 16)
        }
        .font(.system(size: 14))
        .padding(24)
        .frame(width: 380)
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 9)
                .frame(minWidth: 52, minHeight: 25)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        }
        .frame(height: 38)
        .accessibilityElement(children: .combine)
    }
}
