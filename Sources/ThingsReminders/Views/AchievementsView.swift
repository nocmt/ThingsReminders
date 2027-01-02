import SwiftUI
import ThingsRemindersCore

struct AchievementsView: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var rules = false
    @State private var detail: AchievementSummary.Medal?
    private let colors: [Color] = [.orange, ThingsTheme.accentBlue, .teal]

    var body: some View {
        TimelineView(.everyMinute) { time in
            let stats = AchievementSummary(items: state.reminders, sessions: state.focusSessions,
                                           days: state.visitDays, now: time.date)
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("成就与勋章").font(.title2.bold())
                    Spacer()
                    Button { rules.toggle() } label: { Label("计分规则", systemImage: "info.circle") }
                        .foregroundStyle(.secondary)
                        .popover(isPresented: $rules) { scoreDetails(stats) }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 26, height: 26)
                            .background(.quaternary, in: Circle())
                    }.keyboardShortcut(.cancelAction).accessibilityLabel("关闭")
                }
                HStack(spacing: 24) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.24), lineWidth: 6)
                        let base = AchievementSummary.levels[stats.level - 1]
                        let fraction = stats.next.map { Double(stats.score - base) / Double($0 - base) } ?? 1
                        Circle().trim(from: 0, to: fraction).stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 2) {
                            Image(systemName: "crown.fill").font(.title3).foregroundStyle(.yellow)
                            Text("Lv. \(stats.level)").font(.headline)
                        }
                    }.frame(width: 80, height: 80)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("成就值").opacity(0.85)
                        Text("\(stats.score)").font(.system(size: 34, weight: .bold, design: .rounded))
                        Text(stats.next.map { "距离下一级还差 \($0 - stats.score) 分" } ?? "已达到最高等级")
                            .font(.callout).opacity(0.9)
                    }
                    Spacer()
                    Image(systemName: "trophy.fill").font(.system(size: 86)).opacity(0.15)
                }.foregroundStyle(.white).padding(24)
                .background(LinearGradient(colors: [Color.indigo, ThingsTheme.accentBlue], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 18))
                HStack {
                    Text("我的勋章").font(.headline)
                    Spacer()
                    Text("已解锁 \(stats.medals.reduce(0) { $0 + $1.rank }) / 18").foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    ForEach(Array(stats.medals.enumerated()), id: \.element.id) { index, medal in
                        Button { detail = medal } label: {
                            VStack(spacing: 10) {
                                ZStack {
                                    Circle().fill(colors[index].opacity(0.13))
                                    Circle().strokeBorder(colors[index].opacity(0.24), lineWidth: 2).padding(4)
                                    Image(systemName: medal.symbol).font(.system(size: 32, weight: .medium))
                                        .foregroundStyle(medal.rank > 0 ? colors[index] : Color.secondary)
                                }.frame(width: 74, height: 74)
                                Text(medal.id).font(.headline)
                                HStack(spacing: 4) {
                                    ForEach(0..<6, id: \.self) { i in
                                        Capsule().fill(i < medal.rank ? colors[index] : Color.secondary.opacity(0.18))
                                            .frame(width: 14, height: 5)
                                    }
                                }
                                Text("\(medal.value) \(medal.unit)").monospacedDigit()
                                Text(medal.target.map { "下一级 \($0) \(medal.unit)" } ?? "已全部解锁")
                                    .foregroundStyle(.secondary).font(.caption)
                            }.frame(maxWidth: .infinity).padding(.vertical, 18)
                            .background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                        }.popover(isPresented: Binding(get: { detail?.id == medal.id }, set: { if !$0 { detail = nil } })) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(medal.id).font(.headline)
                                ForEach(medal.goals, id: \.self) { goal in
                                    Label("\(goal) \(medal.unit)", systemImage: medal.value >= goal ? "checkmark.seal.fill" : "lock")
                                        .foregroundStyle(medal.value >= goal ? colors[index] : .secondary)
                                }
                            }.padding(20)
                        }.help("查看各级解锁条件")
                    }
                }
            }.padding(24).frame(width: 586).buttonStyle(.plain).background(ThingsTheme.canvasBackground)
            .dismissOnOutsideClick(when: !rules && detail == nil)
        }
    }

    private func scoreDetails(_ stats: AchievementSummary) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("计分明细").font(.headline)
            LabeledContent("创建 \(stats.created) 项", value: "+\(stats.created)")
            LabeledContent("完成 \(stats.completed) 项", value: "+\(stats.completed * 5)")
            LabeledContent("按时完成 \(stats.onTime) 项", value: "+\(stats.onTime * 2)")
            LabeledContent("当前逾期 \(stats.overdue) 项", value: "−\(stats.overdue * 2)")
            Divider()
            Text("按现有任务实时计算，最低 0 分。放弃和删除的任务不计分。完成勋章每天最多计 50 项。使用天数从本版本起按本机打开应用的日期统计。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(width: 280)
    }
}
