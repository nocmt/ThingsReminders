import SwiftUI
import ThingsRemindersCore

struct MovePopoverView: View {
    var standaloneProjects: [ReminderList] = []
    let areaGroups: [AreaGroup]
    let currentListID: String?
    var isCurrentlyInInbox: Bool = false
    let selectedCount: Int
    var onMoveToInbox: (() -> Void)? = nil
    let onMoveToArea: (String) -> Void
    let onMoveToProject: (String) -> Void
    let onDismiss: () -> Void

    @State private var query = ""
    @State private var highlightedIndex = 0
    @State private var keyboardScrollToken = UUID()

    private enum DestinationOption: Identifiable {
        case inbox
        case standaloneProject(ReminderList)
        case area(AreaGroup)
        case project(ReminderList)

        var id: String {
            switch self {
            case .inbox: return "smart:inbox"
            case .standaloneProject(let p): return "standalone:\(p.id)"
            case .area(let a): return "area:\(a.name)"
            case .project(let p): return "project:\(p.id)"
            }
        }
    }

    private var filteredOptions: [DestinationOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var options: [DestinationOption] = []

        if onMoveToInbox != nil && (trimmed.isEmpty || "收件箱".contains(trimmed) || "inbox".contains(trimmed)) {
            options.append(.inbox)
        }

        for proj in standaloneProjects {
            if trimmed.isEmpty
                || proj.displayTitle.lowercased().contains(trimmed)
                || proj.title.lowercased().contains(trimmed) {
                options.append(.standaloneProject(proj))
            }
        }

        for area in areaGroups {
            let areaMatches = trimmed.isEmpty || area.name.lowercased().contains(trimmed)
            let matchingProjects = area.projectLists.filter {
                trimmed.isEmpty
                    || $0.displayTitle.lowercased().contains(trimmed)
                    || $0.title.lowercased().contains(trimmed)
            }

            if areaMatches || !matchingProjects.isEmpty {
                options.append(.area(area))
                for proj in matchingProjects {
                    options.append(.project(proj))
                }
            }
        }

        return options
    }

    var body: some View {
        let items = filteredOptions
        VStack(alignment: .leading, spacing: 8) {
            Text(selectedCount > 1 ? "移动 \(selectedCount) 项到…" : "移动到分区或项目")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            IMEAwareTextField(
                text: $query,
                placeholder: "筛选分区或项目…",
                font: .systemFont(ofSize: 12.5),
                isBordered: true,
                autoFocus: true,
                onSubmit: {
                    if items.indices.contains(highlightedIndex) {
                        select(items[highlightedIndex])
                    }
                },
                onCancel: {
                    onDismiss()
                },
                onMoveUp: {
                    if !items.isEmpty {
                        highlightedIndex = max(0, highlightedIndex - 1)
                        keyboardScrollToken = UUID()
                    }
                },
                onMoveDown: {
                    if !items.isEmpty {
                        highlightedIndex = min(items.count - 1, highlightedIndex + 1)
                        keyboardScrollToken = UUID()
                    }
                }
            )

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, option in
                            Button {
                                select(option)
                            } label: {
                                HStack(spacing: 8) {
                                    switch option {
                                    case .inbox:
                                        Image(systemName: "tray.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(Color(hex: SmartList.inbox.accentColorHex))
                                            .frame(width: 14)
                                        Text("收件箱")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if isCurrentlyInInbox {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(ThingsTheme.accentBlue)
                                        }
                                    case .standaloneProject(let proj):
                                        CircularProgressPie(
                                            completed: 0,
                                            total: 1,
                                            color: Color(hex: proj.colorHex),
                                            size: 12,
                                            isDecorative: true
                                        )
                                        .frame(width: 14)
                                        Text(proj.displayTitle)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if currentListID == proj.id {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(ThingsTheme.accentBlue)
                                        }
                                    case .area(let area):
                                        Image(systemName: "shippingbox")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Color(hex: area.colorHex))
                                            .frame(width: 14)
                                        Text(area.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if let directID = area.directList?.id, currentListID == directID {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(ThingsTheme.accentBlue)
                                        }
                                    case .project(let proj):
                                        CircularProgressPie(
                                            completed: 0,
                                            total: 1,
                                            color: Color(hex: proj.colorHex),
                                            size: 11.5,
                                            isDecorative: true
                                        )
                                        .frame(width: 14)
                                        .padding(.leading, 14)
                                        Text(proj.displayTitle)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if currentListID == proj.id {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(ThingsTheme.accentBlue)
                                        }
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(index == highlightedIndex ? ThingsTheme.selectedRowBackground : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(option.id)
                            .onHover { hovering in
                                if hovering { highlightedIndex = index }
                            }
                        }
                    }
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 260)
                .onChange(of: keyboardScrollToken) { _, _ in
                    if items.indices.contains(highlightedIndex) {
                        proxy.scrollTo(items[highlightedIndex].id, anchor: .center)
                    }
                }
                .onChange(of: query) { _, newValue in
                    let targetIndex = defaultHighlightedIndex(for: items, query: newValue)
                    highlightedIndex = targetIndex
                    if items.indices.contains(targetIndex) {
                        proxy.scrollTo(items[targetIndex].id, anchor: targetIndex == 0 ? .top : .center)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 260)
        .onAppear {
            highlightedIndex = defaultHighlightedIndex(for: items, query: query)
        }
        .onExitCommand {
            onDismiss()
        }
    }

    private func defaultHighlightedIndex(for items: [DestinationOption], query: String) -> Int {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, let first = items.first else { return 0 }
        if case .area(let firstArea) = first,
           !firstArea.name.lowercased().contains(trimmed),
           let projectIndex = items.firstIndex(where: { option in
               guard case .project(let proj) = option else { return false }
               return proj.displayTitle.lowercased().contains(trimmed)
                   || proj.title.lowercased().contains(trimmed)
           }) {
            return projectIndex
        }
        return 0
    }

    private func select(_ option: DestinationOption) {
        switch option {
        case .inbox:
            onMoveToInbox?()
        case .standaloneProject(let proj):
            onMoveToProject(proj.id)
        case .area(let area):
            onMoveToArea(area.name)
        case .project(let proj):
            onMoveToProject(proj.id)
        }
        onDismiss()
    }
}
