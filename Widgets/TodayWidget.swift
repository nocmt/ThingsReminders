import AppIntents
import EventKit
import SwiftUI
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        let now = Date()
        let tasks = ["整理本周工作计划", "准备产品评审", "阅读与记录"].enumerated().map { index, title in
            WidgetSnapshot.Row(id: "\(index)", title: title, link: "thingsreminders://today", date: now,
                               timed: false, writable: false)
        }
        return TodayEntry(date: now, snapshot: WidgetSnapshot(day: now, pending: 3, tasks: tasks,
                                                               completed: 2, focusMinutes: 45, pomodoros: 1))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .after(Date().addingTimeInterval(1800))))
    }

    private func entries() -> [TodayEntry] {
        let now = Date()
        let calendar = Calendar.current
        let permission = EKEventStore.authorizationStatus(for: .reminder)
        let blocked = permission == .restricted || permission == .denied
        let days = blocked ? [] : WidgetSnapshot.location.flatMap { try? WidgetSnapshot.read(at: $0) } ?? []
        let today = days.first { calendar.isDate($0.day, inSameDayAs: now) }
        var entries = [TodayEntry(date: now, snapshot: today)]
        for day in days where day.day > now {
            entries.append(TodayEntry(date: day.day, snapshot: day))
        }
        return entries
    }
}

struct CompleteTask: AppIntent {
    static let title: LocalizedStringResource = "完成任务"
    static var isDiscoverable: Bool { false }
    @Parameter(title: "任务") var identifier: String

    init() {}
    init(identifier: String) { self.identifier = identifier }

    func perform() async throws -> some IntentResult {
        guard let url = WidgetSnapshot.location,
              EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return .result() }
        var entries = try WidgetSnapshot.read(at: url)
        guard let today = entries.first(where: { Calendar.current.isDateInToday($0.day) }),
              today.tasks.contains(where: { $0.id == identifier && $0.writable }) else { return .result() }
        let store = EKEventStore()
        guard let item = store.calendarItem(withIdentifier: identifier) as? EKReminder,
              !item.isCompleted, item.calendar.allowsContentModifications else { return .result() }
        item.isCompleted = true
        try store.save(item, commit: true)
        entries = try WidgetSnapshot.read(at: url)
        let updated = entries.map { entry in entry.removingCompleted(identifier, now: Date()) }
        _ = try WidgetSnapshot.write(updated, at: url)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

private struct WidgetTaskRow: View {
    let task: WidgetSnapshot.Row
    let overdue: Bool
    let compact: Bool
    let canComplete: Bool

    private var checkbox: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(Color.primary.opacity(canComplete ? 0.48 : 0.31), lineWidth: 1.5)
            .frame(width: 15, height: 15)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: compact ? 3 : 5) {
            if canComplete {
                Button(intent: CompleteTask(identifier: task.id)) { checkbox }
                    .buttonStyle(.plain)
                    .accessibilityLabel("完成 \(task.title)")
            } else {
                checkbox.accessibilityHidden(true)
            }

            Link(destination: URL(string: task.link) ?? URL(string: "thingsreminders://today")!) {
                HStack(spacing: 4) {
                    Text(task.title)
                        .font(.system(size: compact ? 12 : 13, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if overdue {
                        Text("逾期").foregroundStyle(.red).fixedSize()
                    } else if task.timed {
                        Text(task.date, style: .time)
                            .monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                }
                .font(.caption)
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tint(.primary)
        }
        .privacySensitive()
    }
}

struct TodayCard: View {
    private static let accent = Color(.sRGB, red: 76 / 255, green: 116 / 255, blue: 245 / 255)
    let entry: TodayEntry
    let family: WidgetFamily
    private var compact: Bool { family == .systemSmall }
    private var limit: Int { family == .systemLarge ? 8 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("今天").font(.headline.bold())
                if let data = entry.snapshot {
                    Text("\(data.pending)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 19, minHeight: 18)
                        .background(.primary.opacity(0.07), in: Capsule())
                }
                Spacer(minLength: 0)
                Link(destination: URL(string: "thingsreminders://add")!) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Self.accent)
                        .frame(width: 22, height: 22)
                        .background(Self.accent.opacity(0.12), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("添加任务")
            }
            if let data = entry.snapshot {
                if data.tasks.isEmpty {
                    Spacer()
                    Label(data.pending == 0 ? "今天已清空" : "打开清单查看更多", systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    taskList(data)
                }
                Spacer(minLength: 0)
                if !compact {
                    HStack {
                        Label("已完成 \(data.completed)", systemImage: "checkmark.circle")
                        Spacer()
                        Link(destination: URL(string: "thingsreminders://focus")!) {
                            Label("专注 \(data.focusMinutes) 分钟", systemImage: "timer")
                        }.buttonStyle(.plain).tint(.secondary)
                    }.font(.caption).foregroundStyle(.secondary)
                } else if data.pending > limit {
                    Text("还有 \(data.pending - limit) 项").font(.caption).foregroundStyle(.secondary)
                        .padding(.leading, 25)
                }
            } else {
                Spacer()
                Text("打开应用更新今日任务").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func taskList(_ data: WidgetSnapshot) -> some View {
        let tasks = data.tasks.prefix(limit)
        let authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        let start = Calendar.current.startOfDay(for: entry.date)
        return VStack(spacing: 0) {
            ForEach(tasks) { task in
                WidgetTaskRow(task: task, overdue: task.date < start, compact: compact,
                              canComplete: task.writable && authorized)
                    .frame(minHeight: 22, maxHeight: family == .systemLarge ? 33 : 28)
                    .overlay(alignment: .bottom) {
                        if !compact && task.id != tasks.last?.id {
                            Divider().opacity(0.5).padding(.leading, 27)
                        }
                    }
            }
        }
    }
}

struct FocusCard: View {
    let entry: TodayEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("今日专注").font(.headline.bold()).foregroundStyle(Color.primary)
            } icon: {
                Image(systemName: "timer").foregroundStyle(.indigo)
            }
            Spacer()
            if let data = entry.snapshot {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(data.focusMinutes)").font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("分钟").font(.caption)
                }
                Text("\(data.pomodoros) 个番茄").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Label("打开专注", systemImage: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("打开应用查看专注").font(.callout)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

#if !WIDGET_PREVIEW
struct WidgetContent: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry
    var body: some View {
        TodayCard(entry: entry, family: family)
            .widgetURL(URL(string: "thingsreminders://today"))
            .containerBackground(.background, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThingsRemindersToday", provider: TodayProvider()) { entry in
            WidgetContent(entry: entry)
        }
        .configurationDisplayName("今日任务")
        .description("查看今天和逾期的任务，快速添加待办。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThingsRemindersFocus", provider: TodayProvider()) { entry in
            FocusCard(entry: entry).widgetURL(URL(string: "thingsreminders://focus"))
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("今日专注")
        .description("查看今日专注时长和番茄数，点击进入专注。")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct WorkspaceWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        FocusWidget()
    }
}
#endif
