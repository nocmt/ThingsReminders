import SwiftUI
import ThingsRemindersCore

struct TaskDefaultsView: View {
    let bridge: SharedAppBridge
    @AppStorage("entryList") private var listID = ""
    @AppStorage("entryPriority") private var priority = 0
    @AppStorage("entryAlert") private var alert = 0
    @AppStorage("entryAllDayHour") private var allDayHour = -1

    var body: some View {
        VStack(spacing: 22) {
            SettingsGroup("新建任务") {
                option("默认清单", icon: "list.bullet", selection: $listID) {
                    Text("未分组").tag("")
                    ForEach(bridge.cachedLists.filter { $0.allowsContentModifications && !$0.isArchived && !$0.isSomeday }) { list in
                        Text(list.qualifiedDisplayTitle).tag(list.id)
                    }
                }
                Divider()
                option("优先级", icon: "flag", selection: $priority) {
                    ForEach(TaskPriority.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
            }
            SettingsGroup("默认提醒") {
                option("定时任务", icon: "clock", selection: $alert) {
                    Text("无提醒").tag(-1)
                    Text("准时").tag(0)
                    ForEach([5, 15, 30, 60, 120, 1440], id: \.self) { value in
                        Text("提前 \(value) 分钟").tag(value)
                    }
                }
                Divider()
                option("全天任务", icon: "sun.max", selection: $allDayHour) {
                    Text("跟随系统").tag(-1)
                    ForEach(0..<24, id: \.self) { value in
                        Text(String(format: "%02d:00", value)).tag(value)
                    }
                }
            }
        }
    }

    private func option<Value: Hashable, Options: View>(_ title: String, icon: String,
        selection: Binding<Value>, @ViewBuilder options: () -> Options) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(ThingsTheme.accentBlue).frame(width: 18)
            Text(title).fixedSize()
            Spacer(minLength: 8)
            Picker(title, selection: selection, content: options)
                .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless)
                .frame(maxWidth: 265, alignment: .trailing)
        }
        .font(.system(size: 14))
        .frame(height: 52)
    }
}
