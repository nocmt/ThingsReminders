import AppKit
import SwiftUI
import ThingsRemindersCore

struct QuickFindOverlay: View {
    @Bindable var state: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var query = ""
    @State private var filter = QuickFindFilter()
    @State private var showFilters = false
    @State private var expanded = Set<QuickFindPage.Group>()
    @State private var selected: Int?
    @State private var scrollToken = UUID()
    @State private var focusToken = UUID()
    private let blue = ThingsTheme.accentBlue

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let idle = term.isEmpty && !filter.isActive && !state.isQuickNavigation
        let results = idle ? [] : state.quickFindResults(query: term, filter: filter)
        let page = QuickFindPage(results, expanded: expanded, navigation: state.isQuickNavigation)
        ZStack {
            Color.primary.opacity(0.032)
                .ignoresSafeArea().contentShape(Rectangle()).onTapGesture { close() }
            VStack(spacing: 0) {
                searchBar(page)
                Rectangle().fill(blue).frame(height: 1).padding(.horizontal, 19)
                if showFilters { filterBar }
                if page.rows.isEmpty {
                    VStack(spacing: 24) {
                        SearchIllustration().frame(width: 148, height: 118)
                        Text(idle ? "搜索任务、标签和清单" : "没有找到匹配的结果")
                            .font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 30)
                } else {
                    resultsView(page)
                }
            }
            .frame(width: 556, height: 424)
            .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 13))
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.secondary.opacity(0.13)))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 3)
        }
        .onAppear {
            NSApp.keyWindow?.makeFirstResponder(nil)
            query = state.quickFindInitialQuery
            state.quickFindInitialQuery = ""
        }
        .onDisappear { state.isQuickNavigation = false }
        .onChange(of: query) { resetResults() }
        .onChange(of: filter) { resetResults() }
        .onExitCommand { close() }
    }

    private func close() { state.isQuickFindPresented = false }

    private func resetResults() {
        selected = nil
        expanded.removeAll()
        scrollToken = UUID()
    }

    private func searchBar(_ page: QuickFindPage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 18)).foregroundStyle(.secondary)
                .frame(width: 26)
            IMEAwareTextField(
                text: $query, placeholder: state.isQuickNavigation ? "跳转到清单" : "搜索",
                font: .systemFont(ofSize: 16), autoFocus: true,
                onSubmit: { activate(selected ?? 0, in: page) }, onCancel: close,
                onMoveUp: { move(-1, in: page) }, onMoveDown: { move(1, in: page) }
            )
            .id(focusToken)
            if !query.isEmpty {
                iconButton("清空搜索", icon: "xmark.circle.fill") {
                    query = ""
                    focusToken = UUID()
                }
            }
            if !state.isQuickNavigation {
                iconButton(filter.isActive ? "已启用筛选" : "筛选任务", icon: "line.3.horizontal.decrease.circle", active: showFilters || filter.isActive) {
                    showFilters.toggle()
                }
            }
            iconButton("关闭搜索", icon: "xmark", action: close)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    private func iconButton(_ label: String, icon: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? blue : .secondary)
                .frame(width: 28, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).help(label)
    }

    private func move(_ delta: Int, in page: QuickFindPage) {
        guard !page.rows.isEmpty else { return }
        selected = min(page.rows.count - 1, max(0, (selected ?? -1) + delta))
        scrollToken = UUID()
    }

    private func activate(_ index: Int, in page: QuickFindPage) {
        guard page.rows.indices.contains(index) else { return }
        switch page.rows[index] {
        case .match(let match):
            state.activateQuickFindMatch(match)
        case .more(let group, _):
            expanded.insert(group)
            selected = index
            scrollToken = UUID()
        }
    }

    private func resultsView(_ page: QuickFindPage) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(page.rows.enumerated()), id: \.element.id) { index, row in
                        VStack(alignment: .leading, spacing: 0) {
                            if let group = page.headings[index] {
                                Text(group.rawValue).font(.system(size: 12, weight: .semibold))
                                    .padding(.horizontal, 9).padding(.top, 15).padding(.bottom, 7)
                            }
                            Button { activate(index, in: page) } label: {
                                resultLabel(row)
                                    .padding(.horizontal, 9)
                                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                                    .background(selected == index ? Color.secondary.opacity(0.11) : .clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { if $0 { selected = index } }
                            .contextMenu {
                                if case .match(.destination(let dest, _, _, _, _)) = row {
                                    Button("在新窗口中打开") {
                                        openWindow(id: "main", value: WindowOpenRequest(destination: dest))
                                        close()
                                    }
                                }
                            }
                        }
                        .id(row.id)
                    }
                }
                .padding(.horizontal, 11).padding(.bottom, 16)
                .appScrollBarStyle(.slimOverlay)
            }
            .onChange(of: scrollToken) {
                let index = selected ?? 0
                if page.rows.indices.contains(index) {
                    proxy.scrollTo(page.rows[index].id, anchor: index == 0 ? .top : nil)
                }
            }
        }
    }

    @ViewBuilder private func resultLabel(_ row: QuickFindPage.Row) -> some View {
        HStack(spacing: 9) {
            switch row {
            case .more(_, let count):
                Text("查看更多（\(count)）").font(.system(size: 13)).foregroundStyle(blue)
            case .match(.reminder(let item, let listTitle, let color)):
                Image(systemName: item.isCanceled ? "xmark.square.fill" : item.isCompleted ? "checkmark.square.fill" : "square")
                    .foregroundStyle(item.isCompleted ? Color.secondary.opacity(0.5) : Color(hex: color))
                    .frame(width: 15)
                VStack(alignment: .leading, spacing: 3) {
                    highlighted(item.title.isEmpty ? "无标题待办" : item.title)
                    if let snippet = snippet(for: item) {
                        highlighted(snippet).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 5)
                Spacer(minLength: 0)
                if filter.isActive, let date = TaskDateFormatter.badgeText(for: item) {
                    Text(date.text).font(.caption).foregroundStyle(date.isOverdue ? ThingsTheme.overdueRed : .secondary)
                }
                Text(listTitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .truncationMode(.middle).frame(maxWidth: 105, alignment: .trailing)
            case .match(.tag(let tag, let count)):
                Image(systemName: "tag").frame(width: 15).foregroundStyle(blue)
                highlighted("#" + tag)
                Spacer()
                Text("\(count) 项").font(.caption).foregroundStyle(.secondary)
            case .match(.destination(_, let title, let subtitle, let color, let icon)):
                Image(systemName: icon).frame(width: 15).foregroundStyle(Color(hex: color))
                highlighted(title)
                Spacer()
                highlighted(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 14)).lineLimit(1)
    }

    private func snippet(for item: ReminderItem) -> String? {
        guard !term.isEmpty, item.title.range(of: term, options: .caseInsensitive) == nil else { return nil }
        let fields = [item.notesBody] + item.checklist.map(\.title) + item.displayTags.map { "#" + $0 }
        for field in fields {
            guard let match = field.range(of: term, options: .caseInsensitive) else { continue }
            let prefix = field[..<match.lowerBound].suffix(12)
            return (prefix.startIndex == field.startIndex ? "" : "…") +
                field[prefix.startIndex...].prefix(120).replacingOccurrences(of: "\n", with: " ")
        }
        return nil
    }

    private func highlighted(_ text: String) -> Text {
        guard !term.isEmpty else { return Text(verbatim: text) }
        var result = AttributedString()
        var rest = text[...]
        while let match = rest.range(of: term, options: .caseInsensitive), !match.isEmpty {
            result += AttributedString(rest[..<match.lowerBound])
            var word = AttributedString(rest[match])
            word.backgroundColor = Color(hex: "#FFCF64")
            word.foregroundColor = .black
            result += word
            rest = rest[match.upperBound...]
        }
        result += AttributedString(rest)
        return Text(result)
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Picker("日期", selection: $filter.schedule) {
                ForEach(QuickFindFilter.Schedule.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .frame(width: 112)
            .help("按排期筛选。未来七天从明天开始计算")
            Picker("优先级", selection: $filter.priority) {
                Text("全部优先级").tag(nil as TaskPriority?)
                ForEach(TaskPriority.allCases) { priority in
                    Text(priority == .none ? "无优先级" : "\(priority.displayName)优先级").tag(Optional(priority))
                }
            }
            .frame(width: 125)
            Picker("标签", selection: $filter.tag) {
                Text("全部标签").tag(nil as String?)
                ForEach(state.allKnownTags, id: \.self) { tag in
                    Text("#\(tag)").tag(Optional(tag))
                }
            }
            .frame(maxWidth: 155)
            Spacer(minLength: 0)
            Button("重置") { filter = QuickFindFilter() }
                .buttonStyle(.link)
                .disabled(!filter.isActive)
        }
        .labelsHidden()
        .controlSize(.regular)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

}

private struct SearchIllustration: View {
    var body: some View {
        Canvas { context, _ in
            let blue = ThingsTheme.accentBlue
            let ink = Color(hex: "#203665")
            var backdrop = Path()
            backdrop.move(to: CGPoint(x: 12, y: 73))
            backdrop.addCurve(to: CGPoint(x: 122, y: 17), control1: CGPoint(x: -8, y: 29), control2: CGPoint(x: 113, y: -14))
            backdrop.addCurve(to: CGPoint(x: 75, y: 102), control1: CGPoint(x: 137, y: 58), control2: CGPoint(x: 172, y: 76))
            backdrop.addCurve(to: CGPoint(x: 12, y: 73), control1: CGPoint(x: 6, y: 127), control2: CGPoint(x: 37, y: 94))
            context.fill(backdrop, with: .color(Color.secondary.opacity(0.065)))
            var strap = Path()
            strap.move(to: CGPoint(x: 62, y: 65))
            strap.addCurve(to: CGPoint(x: 105, y: 69), control1: CGPoint(x: 72, y: 125), control2: CGPoint(x: 104, y: 122))
            context.stroke(strap, with: .color(ink), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
            context.fill(Path(roundedRect: CGRect(x: 48, y: 44, width: 53, height: 18), cornerRadius: 6), with: .color(ink))
            for x: CGFloat in [49, 99] {
                let lens = CGRect(x: x - 22, y: 33, width: 44, height: 44)
                let body = Path(roundedRect: CGRect(x: x - 17, y: 24, width: 34, height: 42), cornerRadius: 12)
                context.fill(body, with: .color(blue))
                context.stroke(body, with: .color(ink), lineWidth: 1.4)
                context.fill(Path(ellipseIn: lens), with: .color(.white))
                context.stroke(Path(ellipseIn: lens), with: .color(ink), lineWidth: 1.5)
                context.fill(Path(ellipseIn: lens.insetBy(dx: 5, dy: 5)), with: .color(x < 74 ? ink : blue))
                var shine = Path()
                shine.move(to: CGPoint(x: x - 10, y: 54))
                shine.addQuadCurve(to: CGPoint(x: x - 2, y: 45), control: CGPoint(x: x - 9, y: 46))
                context.stroke(shine, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            for point in [CGPoint(x: 17, y: 38), CGPoint(x: 124, y: 83), CGPoint(x: 40, y: 95)] {
                context.draw(Text(Image(systemName: "sparkle")).font(.system(size: 11)).foregroundColor(blue), at: point)
            }
        }
        .accessibilityHidden(true)
    }
}
