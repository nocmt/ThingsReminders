import AppKit
import SwiftUI
import ThingsRemindersCore

struct CalendarPromptSection: View {
    let events: [CalendarEventItem]
    let day: Date
    var compact = false

    private var groups: [CalendarPromptGroup] {
        CalendarPromptCategory.allCases.compactMap { category in
            let matching = events.filter { $0.promptCategory == category }
            return matching.isEmpty ? nil : CalendarPromptGroup(category: category, events: matching)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "calendar")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ThingsTheme.accentBlue)
                Text("日历提示")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("\(events.count)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 6)
                HStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text("只读")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(Color.secondary.opacity(0.07), in: Capsule())
            }
            .padding(.horizontal, 12)
            .frame(height: compact ? 36 : 40)

            Divider()
                .opacity(0.45)

            VStack(alignment: .leading, spacing: compact ? 8 : 11) {
                ForEach(groups) { group in
                    CalendarPromptGroupView(group: group, day: day, compact: compact)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, compact ? 8 : 11)
        }
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ThingsTheme.cardBackground)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.12), lineWidth: 1)
        }
        .animation(ThingsMotion.section, value: events)
        .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("日历提示，\(events.count) 项")
    }
}

private struct CalendarPromptGroup: Identifiable {
    let category: CalendarPromptCategory
    let events: [CalendarEventItem]

    var id: CalendarPromptCategory { category }
}

private struct CalendarPromptGroupView: View {
    let group: CalendarPromptGroup
    let day: Date
    let compact: Bool

    private var sourceSummary: String {
        var seen: Set<String> = []
        let sources = group.events.compactMap { event -> String? in
            let title = event.calendarTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(title).inserted else { return nil }
            return title
        }
        return sources.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 5) {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(group.category.tint.opacity(0.13))
                    Image(systemName: group.category.systemImage)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                        .foregroundStyle(group.category.tint)
                }
                .frame(width: compact ? 23 : 25, height: compact ? 23 : 25)

                Text(group.category.title)
                    .font(.system(size: compact ? 12 : 12.5, weight: .semibold))

                Text("\(group.events.count)")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)

                if !sourceSummary.isEmpty {
                    Text(sourceSummary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 1) {
                ForEach(Array(group.events.enumerated()), id: \.element.id) { index, event in
                    CalendarEventPromptRow(
                        event: event,
                        day: day,
                        category: group.category,
                        compact: compact
                    )
                    if index < group.events.count - 1 {
                        Divider()
                            .opacity(0.25)
                            .padding(.leading, compact ? 31 : 34)
                    }
                }
            }
        }
    }
}

private struct CalendarEventPromptRow: View {
    let event: CalendarEventItem
    let day: Date
    let category: CalendarPromptCategory
    let compact: Bool

    @State private var isHovered = false
    @State private var showDetails = false

    private var displayTitle: String {
        let trimmed = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "无标题日程" }
        let suffixes = ["（休）", "(休)", "（班）", "(班)"]
        if let suffix = suffixes.first(where: trimmed.hasSuffix) {
            return String(trimmed.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    private var statusBadge: String? {
        let title = event.title
        if title.contains("（休）") || title.contains("(休)") {
            return "休"
        }
        if title.contains("（班）") || title.contains("(班)") {
            return "班"
        }
        if category == .anniversary {
            return title.localizedCaseInsensitiveContains("生日") ? "生日" : "纪念"
        }
        if category == .other, event.isAllDay {
            return "全天"
        }
        return nil
    }

    private var timeText: String? {
        guard category == .other, !event.isAllDay else { return nil }
        return event.timeLabel(on: day)
    }

    var body: some View {
        Button {
            showDetails = true
        } label: {
            HStack(spacing: compact ? 8 : 9) {
                Circle()
                    .fill(category.tint.opacity(isHovered ? 1 : 0.76))
                    .frame(width: 6, height: 6)

                VStack(alignment: .leading, spacing: 1) {
                    Text(displayTitle)
                        .font(.system(size: compact ? 12.5 : 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let location = event.location, !location.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 8.5))
                            Text(location)
                                .lineLimit(1)
                        }
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    }
                }

                Spacer(minLength: 6)

                if let statusBadge {
                    Text(statusBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(category.tint)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(category.tint.opacity(0.11), in: Capsule())
                }

                if let timeText {
                    Text(timeText)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.quaternary)
                    .opacity(isHovered ? 1 : 0)
                    .offset(x: isHovered ? 0 : -3)
                    .scaleEffect(isHovered ? 1 : 0.92)
            }
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 5 : 6)
            .frame(maxWidth: .infinity, minHeight: compact ? 34 : 38, alignment: .leading)
            .background(
                category.tint.opacity(isHovered ? 0.075 : 0),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
            .animation(ThingsMotion.hover, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $showDetails, arrowEdge: .bottom) {
            eventDetailPopover
        }
        .accessibilityLabel("\(category.title)，\(displayTitle)，\(event.calendarTitle)")
    }

    private var eventDetailPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                ZStack {
                    Circle()
                        .fill(category.tint.opacity(0.13))
                    Image(systemName: category.systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(category.tint)
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Text(event.calendarTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(event.timeLabel(on: day))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let location = event.location {
                detailLine(icon: "mappin.and.ellipse", text: location)
            }

            if let url = event.url {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Link(url.absoluteString, destination: url)
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                }
            }

            if let notes = event.notes {
                Divider().opacity(0.5)
                ScrollView {
                    Text(styledNotes(from: notes))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .tint(ThingsTheme.accentBlue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 110)
            }

            Divider().opacity(0.5)

            HStack {
                Label("内容来自系统日历，在此只读", systemImage: "lock.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    let refTime = Int(event.startDate.timeIntervalSinceReferenceDate)
                    if let calURL = URL(string: "calshow:\(refTime)") {
                        NSWorkspace.shared.open(calURL)
                    }
                    showDetails = false
                } label: {
                    Label("在“日历”中打开", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    private func detailLine(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func styledNotes(from text: String) -> AttributedString {
        var attributed = NotesLinkDetector.attributedString(from: text)
        for run in attributed.runs where run.link != nil {
            attributed[run.range].underlineStyle = .single
        }
        return attributed
    }
}

private extension CalendarPromptCategory {
    var systemImage: String {
        switch self {
        case .holiday: return "flag.fill"
        case .anniversary: return "heart.fill"
        case .other: return "clock.fill"
        }
    }

    var tint: Color {
        switch self {
        case .holiday: return .orange
        case .anniversary: return Color(red: 0.89, green: 0.35, blue: 0.49)
        case .other: return ThingsTheme.accentBlue
        }
    }
}
