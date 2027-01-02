import SwiftUI
import ThingsRemindersCore

struct TaskAlerts: View {
    @Bindable var state: AppState
    let close: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: tick.date)
            let end = calendar.date(byAdding: .day, value: 7, to: today) ?? tick.date
            let items = state.allReminders().filter { ($0.startDate ?? $0.dueDate ?? .distantFuture) < end }
                .sorted { ($0.startDate ?? $0.dueDate ?? .distantFuture) < ($1.startDate ?? $1.dueDate ?? .distantFuture) }
            VStack(alignment: .leading, spacing: 12) {
                Text("通知中心").font(.title2.bold())
                if items.isEmpty {
                    ContentUnavailableView("最近 7 天没有待办", systemImage: "bell")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 11) {
                            ForEach([true, false], id: \.self) { overdue in
                                let group = items.filter { $0.isAlertOverdue(at: tick.date, calendar: calendar) == overdue }
                                if !group.isEmpty {
                                    Text(overdue ? "已逾期" : "最近 7 天").font(.headline).foregroundStyle(overdue ? Color.red : .secondary)
                                    ForEach(group) { item in
                                        HStack {
                                            Button {
                                                close()
                                                state.openTask(item)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(item.title).lineLimit(2)
                                                    if let date = (overdue ? item.effectiveScheduleDate : (item.startDate ?? item.dueDate)) {
                                                        Text(date.formatted(date: .abbreviated, time: item.hasDueTime ? .shortened : .omitted))
                                                            .font(.caption).foregroundStyle(.secondary)
                                                    }
                                                }
                                            }.buttonStyle(.plain)
                                            Spacer()
                                            Menu {
                                                ForEach([10, 30, 60], id: \.self) { minutes in
                                                    Button("\(minutes) 分钟后提醒") {
                                                        Task { await state.snoozeTask(item.id, minutes: minutes) }
                                                    }
                                                }
                                            } label: { Image(systemName: "clock.arrow.circlepath") }
                                            .menuStyle(.borderlessButton).fixedSize().help("稍后提醒")
                                        }
                                        Divider()
                                    }
                                }
                            }
                        }
                    }
                }
            }.padding(20).frame(width: 350, height: 420).background(ThingsTheme.canvasBackground)
        }
    }
}
