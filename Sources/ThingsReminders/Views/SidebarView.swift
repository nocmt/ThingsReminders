import AppKit
import SwiftUI
import ThingsRemindersCore

struct SidebarView: View {
    private static let areaDragPrefix = "things-area:"

    @Bindable var state: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var tagsExpanded = true
    @State private var hoveredDestination: SmartList?
    @State private var hoveredTag: String?
    @State private var dropTargetedSmartList: SmartList?
    @State private var dropTargetedAreaName: String?
    @State private var dropTargetedProjectID: String?
    @State private var dropTargetedProjectBottomArea: String?
    @State private var isDropTargetedStandaloneProjectBottom = false
    @State private var isDropTargetedAreaBottom = false
    @State private var draggedProjectID: String?
    @State private var draggedAreaName: String?
    @State private var autoExpandAreaName: String?
    @State private var autoExpandTask: Task<Void, Never>?

    var body: some View {
        let standaloneProjects = state.standaloneProjects
        let activeAreas = state.areaGroups
        let selectedDestination = state.selectedDestination
        let collapsedAreaIDs = state.collapsedAreaIDs
        let archivedTotalCount = state.archivedTotalCount

        VStack(spacing: 0) {
            if !activeAreas.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(activeAreas) { area in
                                Button {
                                    state.selectedDestination = .area(area.name)
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: selectedDestination == .area(area.name) ? "folder.fill" : "folder")
                                            .font(.system(size: 16))
                                            .frame(width: 30, height: 30)
                                            .foregroundStyle(Color(hex: area.colorHex))
                                            .background(Color(hex: area.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                        Text(area.name).lineLimit(1).font(.system(size: 12))
                                    }
                                    .frame(width: 55, height: 59)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain).help(area.name).id(area.name)
                                .accessibilityLabel(area.name)
                                .contextMenu {
                                    Button("添加分组…") { addChild(to: area.name) }
                                        .disabled(!area.allowsContentModifications)
                                }
                            }
                        }.padding(.horizontal, 10)
                    }
                    .frame(height: 74)
                    .onChange(of: selectedDestination, initial: true) { _, dest in
                        switch dest {
                        case .area(let name): proxy.scrollTo(name, anchor: .center)
                        case .project(let id):
                            if let name = state.projectList(for: id)?.areaName { proxy.scrollTo(name, anchor: .center) }
                        case .smart: break
                        }
                    }
                }
                Divider().padding(.horizontal, 12)
            } else {
                Color.clear.frame(height: 34)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    smartRow(.all, selectedDestination: selectedDestination)
                    smartRow(.today, selectedDestination: selectedDestination)
                    smartRow(.week, selectedDestination: selectedDestination)
                    smartRow(.upcoming, selectedDestination: selectedDestination)
                    smartRow(.anytime, selectedDestination: selectedDestination)
                    Divider()
                        .opacity(0.55)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)

                    HStack {
                        Text("清单")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button { state.isNewListSheetPresented = true } label: {
                            Image(systemName: "plus").font(.system(size: 16, weight: .medium))
                                .frame(width: 32, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("添加清单").accessibilityLabel("添加清单")
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)

                    // Standalone (area-less) Projects (backed by "项目/<名称>" native lists)
                    ForEach(Array(standaloneProjects.enumerated()), id: \.element.id) { index, proj in
                        standaloneProjectRow(
                            proj,
                            index: index,
                            standaloneProjects: standaloneProjects,
                            activeAreas: activeAreas,
                            selectedDestination: selectedDestination
                        )
                    }

                    if standaloneProjects.count > 1 {
                        standaloneProjectBottomDropZone(lastProjectID: standaloneProjects.last?.id)
                    }

                    // Areas with nested collapsible Projects (backed by "清单/分组" native lists)
                    ForEach(Array(activeAreas.enumerated()), id: \.element.id) { index, area in
                        areaSection(
                            area,
                            index: index,
                            activeAreas: activeAreas,
                            selectedDestination: selectedDestination,
                            collapsedAreaIDs: collapsedAreaIDs
                        )
                    }

                    if activeAreas.count > 1 {
                        areaBottomDropZone(lastAreaName: activeAreas.last?.name)
                    }

                    if archivedTotalCount > 0 {
                        archivedSection(
                            totalCount: archivedTotalCount,
                            selectedDestination: selectedDestination,
                            collapsedAreaIDs: collapsedAreaIDs
                        )
                    }
                    tagSection
                    Divider().opacity(0.55).padding(.vertical, 13)
                    smartRow(.logbook, selectedDestination: selectedDestination)
                    smartRow(.abandoned, selectedDestination: selectedDestination)
                    smartRow(.trash, selectedDestination: selectedDestination)
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appScrollBarStyle(.hidden)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let release = state.bridge.visibleUpdateBannerRelease {
                HStack(spacing: 6) {
                    Button {
                        state.bridge.onOpenUpdateWindow?()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ThingsTheme.accentBlue)
                            Text("发现新版本 v\(release.version)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.bridge.dismissedUpdateBannerVersion = release.version
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("暂不提醒")
                    .accessibilityLabel("关闭更新提示")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(ThingsTheme.accentBlue.opacity(0.11))
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

        }
        .background(ThingsTheme.canvasBackground)
        .onChange(of: state.selectedDestination) { _, destination in
            switch destination {
            case .area(let name):
                withAnimation(.easeInOut(duration: 0.22)) {
                    state.expandOnlyArea(name)
                }
            case .project(let id):
                if let areaName = state.projectList(for: id)?.areaName {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        state.expandOnlyArea(areaName)
                    }
                }
            case .smart:
                break
            }
        }
        .onHover { _ in
            if NSEvent.pressedMouseButtons == 0 && (
                state.bridge.activeDragKind != nil
                || draggedProjectID != nil
                || draggedAreaName != nil
                || dropTargetedSmartList != nil
                || dropTargetedAreaName != nil
                || dropTargetedProjectID != nil
                || dropTargetedProjectBottomArea != nil
                || isDropTargetedStandaloneProjectBottom
                || isDropTargetedAreaBottom
            ) {
                clearDragState()
            }
        }
        .onDisappear {
            cancelAutoExpand()
        }
    }

    private func clearDragState() {
        state.bridge.activeDragKind = nil
        draggedProjectID = nil
        draggedAreaName = nil
        dropTargetedSmartList = nil
        dropTargetedAreaName = nil
        dropTargetedProjectID = nil
        dropTargetedProjectBottomArea = nil
        isDropTargetedStandaloneProjectBottom = false
        isDropTargetedAreaBottom = false
        cancelAutoExpand()
    }

    private func cancelAutoExpand() {
        autoExpandTask?.cancel()
        autoExpandTask = nil
        autoExpandAreaName = nil
    }

    private func addChild(to name: String) {
        state.newProjectAreaName = name
        state.isNewProjectSheetPresented = true
    }

    private var tagSection: some View {
        let tags = state.allKnownTags
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) { tagsExpanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tagsExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 10)
                        Text("标签").font(.system(size: 12, weight: .semibold))
                        Spacer()
                    }
                    .frame(height: 30).contentShape(Rectangle())
                }
                .accessibilityLabel(tagsExpanded ? "折叠标签" : "展开标签")
                if !tags.isEmpty {
                    Button { state.isTagsManagerPresented = true } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium))
                            .frame(width: 32, height: 30).contentShape(Rectangle())
                    }
                    .help("管理标签").accessibilityLabel("管理标签")
                }
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .padding(.trailing, 12)
            if tagsExpanded {
                if tags.isEmpty {
                    Text("在任务描述里输入 #标签，即可在这里跨清单查看任务。")
                        .font(.system(size: 12.5)).foregroundStyle(.secondary)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    ForEach(tags, id: \.self) { tag in
                        tagRow(tag)
                    }
                }
            }
        }
        .padding(.top, 12)
    }

    private func tagRow(_ tag: String) -> some View {
        let selected = state.selectedDestination == .smart(.tagged)
            && state.selectedTagFilter?.caseInsensitiveCompare(tag) == .orderedSame
        return Button {
            state.browseTag(tag)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "tag").font(.system(size: 14)).frame(width: 18)
                Text(tag).lineLimit(1).truncationMode(.middle)
                    .font(.system(size: 14.5, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 35)
            .background(selected ? Color.secondary.opacity(0.11) : hoveredTag == tag ? ThingsTheme.hoverRowBackground : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("#" + tag)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(ThingsMotion.hover, value: hoveredTag == tag)
        .animation(ThingsMotion.selection, value: selected)
        .onHover { inside in
            if inside { hoveredTag = tag }
            else if hoveredTag == tag { hoveredTag = nil }
        }
    }

    private func smartRow(_ smart: SmartList, selectedDestination: SidebarDestination) -> some View {
        let isSelected = selectedDestination == .smart(smart)
        let count = state.sidebarBadgeCount(for: smart)
        let overdue = smart == .today ? state.overdueCountForToday() : 0
        let isDropTarget = dropTargetedSmartList == smart
        let acceptsDrop = (smart != .all && smart != .calendar && smart != .matrix && smart != .week && smart != .trash && smart != .abandoned)

        return Button {
            state.selectedDestination = .smart(smart)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: smart.systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .frame(width: 18)

                Text(smart.title)
                    .font(.system(size: 14.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                if overdue > 0 {
                    Text("\(overdue)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(ThingsTheme.overdueRed))
                }

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isDropTarget ? ThingsTheme.accentBlue.opacity(0.14) : (isSelected ? Color.secondary.opacity(0.11)
                        : hoveredDestination == smart ? ThingsTheme.hoverRowBackground : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(ThingsTheme.accentBlue, lineWidth: isDropTarget ? 1.5 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(ThingsMotion.hover, value: hoveredDestination == smart)
        .animation(ThingsMotion.selection, value: isSelected)
        .onHover { inside in
            if inside { hoveredDestination = smart }
            else if hoveredDestination == smart { hoveredDestination = nil }
        }
        .dropDestination(for: String.self) { payloads, _ in
            defer { clearDragState() }
            guard acceptsDrop,
                  let raw = payloads.first,
                  !raw.hasPrefix(Self.areaDragPrefix),
                  let payload = DragPayload.parse(raw) else {
                return false
            }
            switch payload {
            case .tasks:
                break
            case .project(let sourceID):
                guard smart == .someday || (smart == .anytime && state.projectList(for: sourceID)?.isSomeday == true) else {
                    return false
                }
            }
            Task { @MainActor in
                await state.handleDrop(payload, ontoSmartList: smart)
            }
            return true
        } isTargeted: { targeted in
            guard acceptsDrop else { return }
            if targeted {
                let allowsProject = (smart == .someday) || (smart == .anytime && draggedProjectID.flatMap { state.projectList(for: $0)?.isSomeday } == true)
                if draggedAreaName != nil || (state.bridge.activeDragKind == .project && !allowsProject) {
                    if dropTargetedSmartList == smart { dropTargetedSmartList = nil }
                    return
                }
                dropTargetedSmartList = smart
            } else if dropTargetedSmartList == smart {
                dropTargetedSmartList = nil
            }
        }
        .contextMenu {
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .smart(smart)))
            }
        }
    }

    private var areaInsertionLine: some View {
        Capsule()
            .fill(ThingsTheme.accentBlue)
            .frame(height: 2)
            .padding(.horizontal, 6)
    }

    private func areaBottomDropZone(lastAreaName: String?) -> some View {
        Color.clear
            .frame(height: 14)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if isDropTargetedAreaBottom {
                    areaInsertionLine
                        .offset(y: 1)
                }
            }
            .dropDestination(for: String.self) { payloads, _ in
                defer { clearDragState() }
                guard let raw = payloads.first,
                      raw.hasPrefix(Self.areaDragPrefix) else {
                    return false
                }
                let sourceArea = String(raw.dropFirst(Self.areaDragPrefix.count))
                guard !sourceArea.isEmpty else { return false }
                if let lastAreaName,
                   sourceArea.caseInsensitiveCompare(lastAreaName) == .orderedSame {
                    return false
                }
                state.reorderArea(named: sourceArea, before: nil)
                return true
            } isTargeted: { targeted in
                if targeted, let draggedArea = draggedAreaName {
                    let isAlreadyLast = lastAreaName.map {
                        draggedArea.caseInsensitiveCompare($0) == .orderedSame
                    } ?? true
                    if !isAlreadyLast {
                        isDropTargetedAreaBottom = true
                    } else if isDropTargetedAreaBottom {
                        isDropTargetedAreaBottom = false
                    }
                } else if isDropTargetedAreaBottom {
                    isDropTargetedAreaBottom = false
                }
            }
    }

    @ViewBuilder
    private func areaSection(
        _ area: AreaGroup,
        index areaIndex: Int,
        activeAreas: [AreaGroup],
        selectedDestination: SidebarDestination,
        collapsedAreaIDs: Set<String>
    ) -> some View {
        let projects = area.projectLists
        let isCollapsed = collapsedAreaIDs.contains(area.name)
        let isSelected = selectedDestination == .area(area.name)
        let openCount = state.areaOpenCount(for: area.name)
        let isDropTarget = dropTargetedAreaName == area.name
        let isAreaDragDropTarget = isDropTarget && draggedAreaName != nil
        let isContentDropTarget = isDropTarget && draggedAreaName == nil
        let isAreaMoveDown: Bool = {
            guard isAreaDragDropTarget,
                  let draggedAreaName,
                  let sourceIndex = activeAreas.firstIndex(where: { $0.name.caseInsensitiveCompare(draggedAreaName) == .orderedSame }) else {
                return false
            }
            return sourceIndex < areaIndex
        }()

        HStack(spacing: 4) {
            HStack(spacing: 9) {
                Image(systemName: "folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: area.colorHex))
                    .frame(width: 18)

                Text(area.name)
                    .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if openCount > 0 {
                    Text("\(openCount)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, projects.isEmpty ? 10 : 2)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)

            if area.allowsContentModifications {
                Button { addChild(to: area.name) } label: {
                    Image(systemName: "plus").font(.system(size: 14))
                        .frame(width: 26, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("添加分组").accessibilityLabel("添加分组")
            }
            if !projects.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        state.toggleAreaCollapsed(area.name)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .frame(width: 18, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .accessibilityLabel(isCollapsed ? "展开清单" : "折叠清单")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isContentDropTarget ? ThingsTheme.accentBlue.opacity(0.14) : (isSelected ? Color.secondary.opacity(0.1) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ThingsTheme.accentBlue, lineWidth: isContentDropTarget ? 1.5 : 0)
        )
        .overlay(alignment: isAreaMoveDown ? .bottom : .top) {
            if isAreaDragDropTarget {
                areaInsertionLine
                    .offset(y: isAreaMoveDown ? 1 : -1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.22)) {
                state.selectedDestination = .area(area.name)
                state.expandOnlyArea(area.name)
            }
        }
        .onDrag {
            state.bridge.activeDragKind = .project
            draggedAreaName = area.name
            draggedProjectID = nil
            return NSItemProvider(object: "\(Self.areaDragPrefix)\(area.name)" as NSString)
        } preview: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: area.colorHex))
                Text(area.name)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.canvasBackground))
        }
        .dropDestination(for: String.self) { payloads, _ in
            defer { clearDragState() }
            guard let raw = payloads.first else { return false }
            if raw.hasPrefix(Self.areaDragPrefix) {
                let sourceArea = String(raw.dropFirst(Self.areaDragPrefix.count))
                guard !sourceArea.isEmpty,
                      sourceArea.caseInsensitiveCompare(area.name) != .orderedSame else {
                    return false
                }
                state.reorderArea(moving: sourceArea, to: area.name)
                return true
            }
            guard let payload = DragPayload.parse(raw) else { return false }
            if case .project(let sourceID) = payload,
               let source = state.projectList(for: sourceID),
               source.areaName.caseInsensitiveCompare(area.name) == .orderedSame {
                return false
            }
            Task { @MainActor in
                await state.handleDrop(payload, ontoArea: area.name)
            }
            return true
        } isTargeted: { targeted in
            if targeted {
                let isValidHighlight: Bool
                if let draggedArea = draggedAreaName {
                    isValidHighlight = draggedArea.caseInsensitiveCompare(area.name) != .orderedSame
                } else if state.bridge.activeDragKind == .project, let pid = draggedProjectID,
                          let src = state.projectList(for: pid) {
                    isValidHighlight = src.areaName.caseInsensitiveCompare(area.name) != .orderedSame
                } else {
                    isValidHighlight = true
                }
                if isValidHighlight {
                    dropTargetedAreaName = area.name
                } else if dropTargetedAreaName == area.name {
                    dropTargetedAreaName = nil
                }

                if isCollapsed && !projects.isEmpty && autoExpandAreaName != area.name && draggedAreaName == nil {
                    cancelAutoExpand()
                    let targetName = area.name
                    autoExpandAreaName = targetName
                    autoExpandTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 550_000_000)
                        guard !Task.isCancelled,
                              autoExpandAreaName == targetName,
                              state.collapsedAreaIDs.contains(targetName) else {
                            return
                        }
                        withAnimation(.easeOut(duration: 0.14)) {
                            state.toggleAreaCollapsed(targetName)
                        }
                        autoExpandAreaName = nil
                        autoExpandTask = nil
                    }
                }
            } else {
                if dropTargetedAreaName == area.name {
                    dropTargetedAreaName = nil
                }
                if autoExpandAreaName == area.name {
                    cancelAutoExpand()
                }
            }
        }
        .contextMenu {
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .area(area.name)))
            }
            Button("添加分组…") {
                state.newProjectAreaName = area.name
                state.isNewProjectSheetPresented = true
            }
            if area.allowsContentModifications {
                Button("归档清单") {
                    Task { await state.archiveArea(named: area.name) }
                }
                Divider()
                Button("编辑清单…") {
                    state.areaBeingEdited = area
                }
                Divider()
                Button(projects.isEmpty ? "删除清单" : "删除清单（含 \(projects.count) 个分组）", role: .destructive) {
                    Task { await state.deleteArea(named: area.name) }
                }
            }
        }

        if !isCollapsed {
            ForEach(Array(projects.enumerated()), id: \.element.id) { projIndex, proj in
                projectRow(
                    proj,
                    index: projIndex,
                    area: area,
                    activeAreas: activeAreas,
                    selectedDestination: selectedDestination
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if projects.count > 1 {
                projectBottomDropZone(area: area)
                    .transition(.opacity)
            }
        }
    }

    private func standaloneProjectBottomDropZone(lastProjectID: String?) -> some View {
        Color.clear
            .frame(height: 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if isDropTargetedStandaloneProjectBottom {
                    areaInsertionLine
                        .offset(y: 1)
                }
            }
            .dropDestination(for: String.self) { payloads, _ in
                defer { clearDragState() }
                guard let raw = payloads.first,
                      !raw.hasPrefix(Self.areaDragPrefix),
                      let payload = DragPayload.parse(raw),
                      case .project(let sourceID) = payload,
                      let source = state.projectList(for: sourceID),
                      !source.hasArea,
                      sourceID != lastProjectID else {
                    return false
                }
                state.reorderProject(id: sourceID, beforeID: nil, inArea: nil)
                return true
            } isTargeted: { targeted in
                if targeted,
                   draggedAreaName == nil,
                   let sourceID = draggedProjectID,
                   let source = state.projectList(for: sourceID),
                   !source.hasArea,
                   sourceID != lastProjectID {
                    isDropTargetedStandaloneProjectBottom = true
                } else if isDropTargetedStandaloneProjectBottom {
                    isDropTargetedStandaloneProjectBottom = false
                }
            }
    }

    private func standaloneProjectRow(
        _ proj: ReminderList,
        index projIndex: Int,
        standaloneProjects: [ReminderList],
        activeAreas: [AreaGroup],
        selectedDestination: SidebarDestination
    ) -> some View {
        let isSelected = selectedDestination == .project(proj.id)
        let progress = state.listProgress(for: proj.id)
        let isDropTarget = dropTargetedProjectID == proj.id
        let draggedProject = draggedProjectID.flatMap { state.projectList(for: $0) }
        let isOptionHeld = NSEvent.modifierFlags.contains(.option)
        let isStandaloneReorder = isDropTarget
            && draggedAreaName == nil
            && draggedProject != nil
            && draggedProject!.id != proj.id
            && !draggedProject!.hasArea
            && !isOptionHeld
        let isContentDropTarget = isDropTarget && !isStandaloneReorder
        let isProjectMoveDown: Bool = {
            guard isStandaloneReorder,
                  let sourceID = draggedProject?.id,
                  let sourceIndex = standaloneProjects.firstIndex(where: { $0.id == sourceID }) else {
                return false
            }
            return sourceIndex < projIndex
        }()
        let siblingProjects = standaloneProjects.filter { $0.id != proj.id }

        return HStack(spacing: 9) {
            CircularProgressPie(
                completed: progress.completed,
                total: progress.total,
                color: Color(hex: proj.colorHex),
                size: 14
            )
            .frame(width: 18)

            Text(proj.displayTitle)
                .font(.system(size: 14.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            ProjectProgressBadge(
                completed: progress.completed,
                total: progress.total,
                color: Color(hex: proj.colorHex),
                style: .fraction
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isContentDropTarget ? ThingsTheme.accentBlue.opacity(0.14) : (isSelected ? Color.secondary.opacity(0.1) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ThingsTheme.accentBlue, lineWidth: isContentDropTarget ? 1.5 : 0)
        )
        .overlay(alignment: isProjectMoveDown ? .bottom : .top) {
            if isStandaloneReorder {
                areaInsertionLine
                    .offset(y: isProjectMoveDown ? 1 : -1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectedDestination = .project(proj.id)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .help("苹果提醒事项列表：\(proj.title)")
        .onDrag {
            state.bridge.activeDragKind = .project
            draggedProjectID = proj.id
            draggedAreaName = nil
            return NSItemProvider(object: DragPayload.project(proj.id).encoded as NSString)
        } preview: {
            HStack(spacing: 6) {
                CircularProgressPie(
                    completed: progress.completed,
                    total: progress.total,
                    color: Color(hex: proj.colorHex),
                    size: 13,
                    isDecorative: true
                )
                Text(proj.displayTitle)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.canvasBackground))
        }
        .dropDestination(for: String.self) { payloads, _ in
            defer { clearDragState() }
            guard let raw = payloads.first,
                  !raw.hasPrefix(Self.areaDragPrefix),
                  let payload = DragPayload.parse(raw) else { return false }
            switch payload {
            case .project(let sourceID):
                guard sourceID != proj.id, let source = state.projectList(for: sourceID) else {
                    return false
                }
                if !source.hasArea {
                    if NSEvent.modifierFlags.contains(.option) {
                        Task { @MainActor in
                            await state.handleDrop(payload, ontoProject: proj.id)
                        }
                    } else {
                        state.reorderProject(moving: sourceID, to: proj.id, inArea: nil)
                    }
                } else {
                    Task { @MainActor in
                        await state.moveProject(listID: sourceID, toAreaName: nil)
                        state.reorderProject(moving: sourceID, to: proj.id, inArea: nil)
                    }
                }
                return true
            case .tasks:
                Task { @MainActor in
                    await state.handleDrop(payload, ontoProject: proj.id)
                }
                return true
            }
        } isTargeted: { targeted in
            if targeted {
                guard draggedAreaName == nil, draggedProjectID != proj.id else {
                    if dropTargetedProjectID == proj.id { dropTargetedProjectID = nil }
                    return
                }
                dropTargetedProjectID = proj.id
            } else if dropTargetedProjectID == proj.id {
                dropTargetedProjectID = nil
            }
        }
        .contextMenu {
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .project(proj.id)))
            }
            if proj.allowsContentModifications {
                Button("移到某天") {
                    Task { await state.setProjectSomeday(listID: proj.id, isSomeday: true) }
                }
                Button("归档分组") {
                    Task { await state.archiveProject(listID: proj.id) }
                }
                if !siblingProjects.isEmpty {
                    Menu("合并到分组") {
                        ForEach(siblingProjects) { target in
                            Button(target.displayTitle) {
                                state.requestMergeProject(sourceListID: proj.id, into: target.id)
                            }
                        }
                    }
                }
            }
            if !activeAreas.isEmpty {
                Menu("移动到清单") {
                    ForEach(activeAreas) { area in
                        Button(area.name) {
                            Task { await state.moveProject(listID: proj.id, toAreaName: area.name) }
                        }
                    }
                }
            }
            if proj.allowsContentModifications {
                Button("编辑分组…") {
                    state.projectListBeingEdited = proj
                }
                Divider()
                Button("删除分组", role: .destructive) {
                    Task { await state.deleteProject(listID: proj.id) }
                }
            }
        }
    }

    private func projectBottomDropZone(area: AreaGroup) -> some View {
        let lastProjectID = area.projectLists.last?.id
        let isTargeted = dropTargetedProjectBottomArea == area.name
        return Color.clear
            .frame(height: 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if isTargeted {
                    Capsule()
                        .fill(ThingsTheme.accentBlue)
                        .frame(height: 2)
                        .padding(.leading, 22)
                        .padding(.trailing, 6)
                        .offset(y: 1)
                }
            }
            .dropDestination(for: String.self) { payloads, _ in
                defer { clearDragState() }
                guard let raw = payloads.first,
                      !raw.hasPrefix(Self.areaDragPrefix),
                      let payload = DragPayload.parse(raw),
                      case .project(let sourceID) = payload,
                      let source = state.projectList(for: sourceID),
                      source.areaName.caseInsensitiveCompare(area.name) == .orderedSame,
                      sourceID != lastProjectID else {
                    return false
                }
                state.reorderProject(id: sourceID, beforeID: nil, inArea: area.name)
                return true
            } isTargeted: { targeted in
                if targeted,
                   draggedAreaName == nil,
                   let sourceID = draggedProjectID,
                   let source = state.projectList(for: sourceID),
                   source.areaName.caseInsensitiveCompare(area.name) == .orderedSame,
                   sourceID != lastProjectID {
                    dropTargetedProjectBottomArea = area.name
                } else if dropTargetedProjectBottomArea == area.name {
                    dropTargetedProjectBottomArea = nil
                }
            }
    }

    private func projectRow(
        _ proj: ReminderList,
        index projIndex: Int,
        area: AreaGroup,
        activeAreas: [AreaGroup],
        selectedDestination: SidebarDestination
    ) -> some View {
        let isSelected = selectedDestination == .project(proj.id)
        let progress = state.listProgress(for: proj.id)
        let isDropTarget = dropTargetedProjectID == proj.id
        let draggedProject = draggedProjectID.flatMap { state.projectList(for: $0) }
        let isOptionHeld = NSEvent.modifierFlags.contains(.option)
        let isSameAreaProjectReorder = isDropTarget
            && draggedAreaName == nil
            && draggedProject != nil
            && draggedProject!.id != proj.id
            && draggedProject!.areaName.caseInsensitiveCompare(area.name) == .orderedSame
            && !isOptionHeld
        let isContentDropTarget = isDropTarget && !isSameAreaProjectReorder
        let isProjectMoveDown: Bool = {
            guard isSameAreaProjectReorder,
                  let sourceID = draggedProject?.id,
                  let sourceIndex = area.projectLists.firstIndex(where: { $0.id == sourceID }) else {
                return false
            }
            return sourceIndex < projIndex
        }()
        let siblingProjects = area.projectLists.filter { $0.id != proj.id }

        return HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal").font(.system(size: 14, weight: .medium))
                .frame(width: 18)
            Text(proj.displayTitle).font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 2)
            if progress.total > progress.completed {
                Text("\(progress.total - progress.completed)").font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Circle().fill(Color(hex: proj.colorHex)).frame(width: 8, height: 8)
        }
        .frame(minHeight: 26)
        .padding(.leading, 26)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isContentDropTarget ? ThingsTheme.accentBlue.opacity(0.14) : (isSelected ? Color.secondary.opacity(0.1) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ThingsTheme.accentBlue, lineWidth: isContentDropTarget ? 1.5 : 0)
        )
        .overlay(alignment: isProjectMoveDown ? .bottom : .top) {
            if isSameAreaProjectReorder {
                Capsule()
                    .fill(ThingsTheme.accentBlue)
                    .frame(height: 2)
                    .padding(.leading, 22)
                    .padding(.trailing, 6)
                    .offset(y: isProjectMoveDown ? 1 : -1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectedDestination = .project(proj.id)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .help("苹果提醒事项列表：\(proj.title)")
        .onDrag {
            state.bridge.activeDragKind = .project
            draggedProjectID = proj.id
            draggedAreaName = nil
            return NSItemProvider(object: DragPayload.project(proj.id).encoded as NSString)
        } preview: {
            HStack(spacing: 6) {
                CircularProgressPie(
                    completed: progress.completed,
                    total: progress.total,
                    color: Color(hex: proj.colorHex),
                    size: 13,
                    isDecorative: true
                )
                Text(proj.displayTitle)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(ThingsTheme.canvasBackground))
        }
        .dropDestination(for: String.self) { payloads, _ in
            defer { clearDragState() }
            guard let raw = payloads.first,
                  !raw.hasPrefix(Self.areaDragPrefix),
                  let payload = DragPayload.parse(raw) else { return false }
            switch payload {
            case .project(let sourceID):
                guard sourceID != proj.id, let source = state.projectList(for: sourceID) else {
                    return false
                }
                if source.areaName.caseInsensitiveCompare(area.name) == .orderedSame {
                    if NSEvent.modifierFlags.contains(.option) {
                        Task { @MainActor in
                            await state.handleDrop(payload, ontoProject: proj.id)
                        }
                    } else {
                        state.reorderProject(moving: sourceID, to: proj.id, inArea: area.name)
                    }
                } else {
                    Task { @MainActor in
                        await state.moveProject(listID: sourceID, toAreaName: area.name)
                        state.reorderProject(moving: sourceID, to: proj.id, inArea: area.name)
                    }
                }
                return true
            case .tasks:
                Task { @MainActor in
                    await state.handleDrop(payload, ontoProject: proj.id)
                }
                return true
            }
        } isTargeted: { targeted in
            if targeted {
                guard draggedAreaName == nil, draggedProjectID != proj.id else {
                    if dropTargetedProjectID == proj.id { dropTargetedProjectID = nil }
                    return
                }
                dropTargetedProjectID = proj.id
            } else if dropTargetedProjectID == proj.id {
                dropTargetedProjectID = nil
            }
        }
        .contextMenu {
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .project(proj.id)))
            }
            if proj.allowsContentModifications {
                Button("移到某天") {
                    Task { await state.setProjectSomeday(listID: proj.id, isSomeday: true) }
                }
                Button("归档分组") {
                    Task { await state.archiveProject(listID: proj.id) }
                }
                if !siblingProjects.isEmpty {
                    Menu("合并到分组") {
                        ForEach(siblingProjects) { target in
                            Button(target.displayTitle) {
                                state.requestMergeProject(sourceListID: proj.id, into: target.id)
                            }
                        }
                    }
                }
            }
            if proj.allowsContentModifications || activeAreas.count > 1 {
                Menu("移动到清单") {
                    if proj.allowsContentModifications && proj.hasArea {
                        Button("独立清单") {
                            Task { await state.moveProject(listID: proj.id, toAreaName: nil) }
                        }
                        if activeAreas.contains(where: { $0.name != proj.areaName }) {
                            Divider()
                        }
                    }
                    ForEach(activeAreas) { area in
                        if area.name != proj.areaName {
                            Button(area.name) {
                                Task { await state.moveProject(listID: proj.id, toAreaName: area.name) }
                            }
                        }
                    }
                }
            }
            if proj.allowsContentModifications {
                Button("编辑分组…") {
                    state.projectListBeingEdited = proj
                }
                Divider()
                Button("删除分组", role: .destructive) {
                    Task { await state.deleteProject(listID: proj.id) }
                }
            }
        }
    }

    @ViewBuilder
    private func archivedSection(
        totalCount: Int,
        selectedDestination: SidebarDestination,
        collapsedAreaIDs: Set<String>
    ) -> some View {
        let isExpanded = state.bridge.isArchivedSectionExpanded
        VStack(alignment: .leading, spacing: 2) {
            Divider()
                .opacity(0.45)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    state.bridge.isArchivedSectionExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 12)
                    Image(systemName: "archivebox")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("已归档")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(totalCount)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("在原提醒事项中移至最下方") {
                    Task { await state.relocateAllArchivedListsToBottom() }
                }
            }

            if isExpanded {
                ForEach(state.archivedAreaGroups) { area in
                    archivedAreaRow(
                        area,
                        selectedDestination: selectedDestination,
                        collapsedAreaIDs: collapsedAreaIDs
                    )
                }
                ForEach(state.archivedStandaloneProjects) { proj in
                    archivedProjectRow(
                        proj,
                        showAreaSubtitle: true,
                        selectedDestination: selectedDestination
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func archivedAreaRow(
        _ area: AreaGroup,
        selectedDestination: SidebarDestination,
        collapsedAreaIDs: Set<String>
    ) -> some View {
        let isSelected = selectedDestination == .area(area.name)
        let isCollapsed = collapsedAreaIDs.contains { $0.caseInsensitiveCompare(area.name) == .orderedSame }
        let openCount = state.areaOpenCount(for: area.name)

        HStack(spacing: 4) {
            HStack(spacing: 9) {
                Image(systemName: "archivebox")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(area.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if openCount > 0 {
                    Text("\(openCount)")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, area.projectLists.isEmpty ? 10 : 2)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                state.selectedDestination = .area(area.name)
            }

            if !area.projectLists.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        state.toggleAreaCollapsed(area.name)
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 18, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .accessibilityLabel(isCollapsed ? "展开清单" : "折叠清单")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.secondary.opacity(0.1) : Color.clear)
        )
        .contextMenu {
            if area.allowsContentModifications {
                Button("取消归档清单") {
                    Task { await state.unarchiveArea(named: area.name) }
                }
            }
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .area(area.name)))
            }
            if area.allowsContentModifications {
                Divider()
                Button(area.projectLists.isEmpty ? "删除清单" : "删除清单（含 \(area.projectLists.count) 个分组）", role: .destructive) {
                    Task { await state.deleteArea(named: area.name) }
                }
            }
        }

        if !isCollapsed {
            ForEach(area.projectLists) { proj in
                archivedProjectRow(
                    proj,
                    showAreaSubtitle: false,
                    selectedDestination: selectedDestination
                )
            }
        }
    }

    private func archivedProjectRow(
        _ proj: ReminderList,
        showAreaSubtitle: Bool,
        selectedDestination: SidebarDestination
    ) -> some View {
        let isSelected = selectedDestination == .project(proj.id)
        let progress = state.listProgress(for: proj.id)
        return HStack(spacing: 6) {
            CircularProgressPie(
                completed: progress.completed,
                total: progress.total,
                color: Color(hex: proj.colorHex).opacity(0.65),
                size: 12.5
            )
            .frame(width: 15)

            VStack(alignment: .leading, spacing: 0) {
                Text(proj.displayTitle)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if showAreaSubtitle && proj.hasArea {
                    Text(proj.areaName)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 2)

            ProjectProgressBadge(
                completed: progress.completed,
                total: progress.total,
                color: Color(hex: proj.colorHex),
                style: .fraction
            )
            .opacity(0.75)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, showAreaSubtitle ? 20 : 28)
        .padding(.trailing, 8)
        .padding(.vertical, 4.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.secondary.opacity(0.1) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectedDestination = .project(proj.id)
        }
        .contextMenu {
            if proj.allowsContentModifications {
                Button("取消归档分组") {
                    Task { await state.unarchiveProject(listID: proj.id) }
                }
            }
            Button("在新窗口中打开") {
                openWindow(id: "main", value: WindowOpenRequest(destination: .project(proj.id)))
            }
            if proj.allowsContentModifications {
                Divider()
                Button("删除分组", role: .destructive) {
                    Task { await state.deleteProject(listID: proj.id) }
                }
            }
        }
    }

}

struct AreaEditorSheet: View {
    enum Mode {
        case create
        case edit(AreaGroup)
    }

    let mode: Mode
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedHex: String

    init(mode: Mode, onSave: @escaping (String, String) -> Void) {
        self.mode = mode
        self.onSave = onSave
        switch mode {
        case .create:
            _name = State(initialValue: "")
            _selectedHex = State(initialValue: ThingsTheme.listPalette[0])
        case .edit(let area):
            _name = State(initialValue: area.name)
            _selectedHex = State(initialValue: area.colorHex)
        }
    }

    @State private var hasChanges = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isEditing ? "编辑清单" : "新建清单")
                .font(.system(size: 16, weight: .semibold))

            IMEAwareTextField(
                text: $name,
                placeholder: "清单名称（如：工作、生活）",
                font: .systemFont(ofSize: 13),
                isBordered: true,
                autoFocus: true,
                selectAllOnFocus: isEditing,
                onSubmit: { saveAndDismiss() }
            )

            if case .edit(let area) = mode, !area.projectLists.isEmpty {
                Text("将同步更新此清单下 \(area.projectLists.count) 个分组的列表前缀。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("颜色")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                colorPickerRow
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "保存" : "创建") {
                    saveAndDismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .disabled(ReminderList.sanitizedAreaName(name).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 350)
        .onChange(of: name) { _, _ in hasChanges = true }
        .onChange(of: selectedHex) { _, _ in hasChanges = true }
        .dismissOnOutsideClick(when: !hasChanges)
    }

    private var colorPickerRow: some View {
        HStack(spacing: 8) {
            ForEach(ThingsTheme.listPalette, id: \.self) { hex in
                Button {
                    selectedHex = hex
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 22, height: 22)
                        if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func saveAndDismiss() {
        let cleaned = ReminderList.sanitizedAreaName(name)
        guard !cleaned.isEmpty else { return }
        onSave(cleaned, selectedHex)
        dismiss()
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }
}

struct ProjectEditorSheet: View {
    let projectList: ReminderList
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var selectedHex: String

    init(projectList: ReminderList, onSave: @escaping (String, String) -> Void) {
        self.projectList = projectList
        self.onSave = onSave
        _title = State(initialValue: projectList.displayTitle)
        _selectedHex = State(initialValue: projectList.colorHex)
    }

    @State private var hasChanges = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("编辑分组")
                .font(.system(size: 16, weight: .semibold))

            IMEAwareTextField(
                text: $title,
                placeholder: "分组名称",
                font: .systemFont(ofSize: 13),
                isBordered: true,
                autoFocus: true,
                selectAllOnFocus: true,
                onSubmit: { saveAndDismiss() }
            )

            Text("在提醒事项中保存为：\(ReminderList.formattedProjectListTitle(area: projectList.areaName, project: title.isEmpty ? "分组名" : title, archived: projectList.isArchived, someday: projectList.isSomeday))")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("颜色")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(ThingsTheme.listPalette, id: \.self) { hex in
                        Button {
                            selectedHex = hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 22, height: 22)
                                if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    saveAndDismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 360)
        .onChange(of: title) { _, _ in hasChanges = true }
        .onChange(of: selectedHex) { _, _ in hasChanges = true }
        .dismissOnOutsideClick(when: !hasChanges)
    }

    private func saveAndDismiss() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSave(trimmed, selectedHex)
        dismiss()
    }
}
