import SwiftUI
import ThingsRemindersCore

struct WeekPlanner: View {
    @Bindable var state: AppState
    let days: [Date]
    @State private var target: Date?
    @State private var resizingID: String?
    @State private var extra = 0
    private let calendar = Calendar.current
    private let hour: CGFloat = 72

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("未排期").font(.headline)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(state.allReminders().filter { $0.effectiveScheduleDate == nil }) { item in
                            Text(item.title).lineLimit(3).padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                                .draggable(DragPayload.tasks([item.id]).encoded)
                        }
                    }
                }
            }.padding(14).frame(width: 174).background(ThingsTheme.sidebarBackground)
            Divider()
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 46)
                        ForEach(days, id: \.self) { day in
                            Text(day.formatted(.dateTime.weekday().day().locale(Locale(identifier: "zh_CN"))))
                                .font(.callout.weight(.medium)).foregroundStyle(calendar.isDateInToday(day) ? ThingsTheme.accentBlue : Color.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }.frame(height: 42)
                    ScrollView {
                        HStack(alignment: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                ForEach(0..<24, id: \.self) { h in
                                    Text(String(format: "%02d:00", h)).font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary).frame(width: 46, height: hour, alignment: .top).id(h)
                                }
                            }
                            ForEach(days, id: \.self) { day in
                                column(day)
                            }
                        }
                    }.onAppear { proxy.scrollTo(8, anchor: .top) }
                }
            }
        }
    }

    private func column(_ day: Date) -> some View {
        let items = state.reminders(onDay: day, includeCompleted: false, calendar: calendar).filter { $0.hasDueTime }
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    Divider().frame(height: hour, alignment: .top)
                }
            }.background(target == day ? ThingsTheme.accentBlue.opacity(0.08) : .clear)
            Divider().frame(height: hour * 24)
            ForEach(items) { item in
                if let end = item.dueDate {
                    let start = item.scheduleRange()?.start ?? end
                    let length = start < end ? max(15, Int(end.timeIntervalSince(start) / 60)) : 60
                    let beforeDay = max(0, Int(day.timeIntervalSince(start) / 60))
                    let minutes = length + (resizingID == item.id ? extra : 0)
                    let startMinutes = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
                    let top = start < day ? 0 : CGFloat(startMinutes) / 60 * hour
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).lineLimit(2).padding(.horizontal, 6).padding(.top, 3).font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .draggable(DragPayload.tasks([item.id]).encoded)
                        Capsule().fill(ThingsTheme.accentBlue).frame(width: 22, height: 3)
                            .frame(maxWidth: .infinity, minHeight: 15, maxHeight: 15).contentShape(Rectangle())
                            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { value in
                                resizingID = item.id
                                extra = max(15 - length, Int((value.translation.height / hour * 4).rounded()) * 15)
                            }.onEnded { _ in
                                place(item, start: start, minutes: length + extra)
                                resizingID = nil
                                extra = 0
                            })
                    }
                    .frame(height: max(26, min(hour * 24 - top, CGFloat(minutes - beforeDay) / 60 * hour)))
                    .background(ThingsTheme.accentBlue.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                    .padding(.horizontal, 2).offset(y: top)
                    .help("\(item.title) · \(minutes) 分钟")
                    .contextMenu {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { duration in
                            Button("\(duration) 分钟") { place(item, start: start, minutes: duration) }
                        }
                    }.disabled(item.isRecurring)
                }
            }
        }.frame(maxWidth: .infinity).frame(height: hour * 24).contentShape(Rectangle())
        .dropDestination(for: String.self) { strings, point in
            guard let raw = strings.first, case .tasks(let ids) = DragPayload.parse(raw),
                  let id = ids.first, let item = state.reminder(for: id),
                  let start = slot(on: day, y: point.y) else { return false }
            let duration = item.scheduleRange().map { Int($0.end.timeIntervalSince($0.start) / 60) } ?? 60
            place(item, start: start, minutes: duration)
            return true
        } isTargeted: { over in
            if over { target = day } else if target == day { target = nil }
        }
    }

    private func slot(on day: Date, y: CGFloat) -> Date? {
        let index = min(95, max(0, Int(y / hour * 4)))
        let time = calendar.date(bySettingHour: index / 4, minute: (index % 4) * 15, second: 0, of: day)
        return time.flatMap { calendar.isDate($0, inSameDayAs: day) ? $0 : nil }
    }

    private func place(_ item: ReminderItem, start: Date, minutes: Int) {
        let end = start.addingTimeInterval(TimeInterval(minutes * 60))
        Task { await state.applyQuickSchedule(.range(start: start, end: end, isAllDay: false), ids: [item.id]) }
    }
}
