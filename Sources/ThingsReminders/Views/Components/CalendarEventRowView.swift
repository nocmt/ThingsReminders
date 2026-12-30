import AppKit
import SwiftUI
import ThingsRemindersCore

struct CalendarEventRowView: View {
    enum Layout {
        case inline
        case stacked
    }

    let event: CalendarEventItem
    let day: Date
    var compact: Bool = false
    var layout: Layout = .inline

    @State private var isHovered = false
    @State private var showDetails = false

    private var eventColor: Color {
        Color(hex: event.calendarColorHex)
    }

    private var displayTitle: String {
        let trimmed = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "无标题日程" : trimmed
    }

    var body: some View {
        Button {
            showDetails = true
        } label: {
            Group {
                switch layout {
                case .inline:
                    inlineContent
                case .stacked:
                    stackedContent
                }
            }
            .padding(.horizontal, layout == .stacked ? 9 : (compact ? 8 : 10))
            .padding(.vertical, layout == .stacked ? 6 : (compact ? 4 : 6))
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? eventColor.opacity(0.11) : eventColor.opacity(0.055))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .popover(isPresented: $showDetails, arrowEdge: .bottom) {
            eventDetailPopover
        }
        .accessibilityLabel("\(event.timeLabel(on: day)) \(displayTitle)（\(event.calendarTitle)）")
    }

    private var inlineContent: some View {
        HStack(spacing: compact ? 8 : 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(eventColor)
                .frame(width: 3, height: compact ? 15 : 22)

            Text(event.timeLabel(on: day))
                .font(.system(size: compact ? 11 : 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: compact ? 42 : 82, alignment: .leading)

            Text(displayTitle)
                .font(.system(size: compact ? 12 : 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 6)

            if let location = event.location {
                HStack(spacing: 3) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 9.5))
                    Text(location)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                }
                .foregroundStyle(.tertiary)
                .frame(maxWidth: 160, alignment: .trailing)
            }

            Text(event.calendarTitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private var stackedContent: some View {
        HStack(alignment: .center, spacing: 9) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(eventColor)
                .frame(width: 3)
                .frame(minHeight: 30)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(displayTitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 5) {
                    Text(event.timeLabel(on: day))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Text(event.calendarTitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)

                    if let location = event.location {
                        HStack(spacing: 2) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 9))
                            Text(location)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var eventDetailPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(eventColor)
                    .frame(width: 9, height: 9)
                    .padding(.top, 5)

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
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
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text(location)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let url = event.url {
                HStack(spacing: 6) {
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
        .frame(width: 300)
    }

    private func styledNotes(from text: String) -> AttributedString {
        var attributed = NotesLinkDetector.attributedString(from: text)
        for run in attributed.runs where run.link != nil {
            attributed[run.range].underlineStyle = .single
        }
        return attributed
    }
}
