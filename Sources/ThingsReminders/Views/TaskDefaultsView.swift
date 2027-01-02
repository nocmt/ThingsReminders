import SwiftUI
import ThingsRemindersCore

struct TaskDefaultsView: View {
    let bridge: SharedAppBridge
    @AppStorage("entryList") private var listID = ""
    @AppStorage("entryPriority") private var priority = 0
    @AppStorage("entryAlert") private var alert = 0
    @AppStorage("entryAllDayHour") private var allDayHour = -1

    var body: some View {
        Form {
            Section("新建任务") {
                Picker("默认清单", selection: $listID) {
                    Text("未分组").tag("")
                    ForEach(bridge.cachedLists.filter { $0.allowsContentModifications && !$0.isArchived && !$0.isSomeday }) { list in
                        Text(list.qualifiedDisplayTitle).tag(list.id)
                    }
                }
                Picker("优先级", selection: $priority) {
                    ForEach(TaskPriority.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
            }
            Section("默认提醒") {
                Picker("定时任务", selection: $alert) {
                    Text("无提醒").tag(-1)
                    Text("准时").tag(0)
                    ForEach([5, 15, 30, 60, 120, 1440], id: \.self) { value in
                        Text("提前 \(value) 分钟").tag(value)
                    }
                }
                Picker("全天任务", selection: $allDayHour) {
                    Text("跟随系统").tag(-1)
                    ForEach(0..<24, id: \.self) { value in
                        Text(String(format: "%02d:00", value)).tag(value)
                    }
                }
            }
        }.formStyle(.grouped).frame(width: 500, height: 310)
    }
}
