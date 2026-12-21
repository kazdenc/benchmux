import SwiftUI

/// Wraps the terminal in the three-pane workspace: context rail, terminal, workbench.
/// The terminal keeps a stable position in the view tree so toggling the side panels
/// never rebuilds its surfaces.
struct WorkspaceView<ViewModel: TerminalViewModel>: View {
    @ObservedObject var ghostty: Ghostty.App
    @ObservedObject var viewModel: ViewModel
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject private var store = WorkspaceStore.shared
    weak var delegate: (any TerminalViewDelegate)?

    @FocusedValue(\.ghosttySurfacePwd) private var surfacePwd

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                if workspace.railVisible {
                    WorkspaceRail(workspace: workspace, store: .shared, background: ghostty.config.backgroundColor)
                        .frame(width: WorkspaceState.railWidth)
                        .transition(.move(edge: .leading))
                }

                VStack(spacing: 0) {
                    WorkspaceTabStrip(
                        workspace: workspace,
                        leadingInset: workspace.railVisible
                            ? 8
                            : WorkspaceState.windowButtonsWidth
                                + PillMetrics.height(titlebar: workspace.titlebarHeight) + 4)
                    Divider()
                    TerminalView(ghostty: ghostty, viewModel: viewModel, delegate: delegate)
                        .overlay {
                            if workspace.activeContextID == nil {
                                ZStack {
                                    ghostty.config.backgroundColor
                                    EmptyStateView(
                                        art: .folder,
                                        title: "No projects",
                                        message: "Each project gets its own tabs.",
                                        action: ("New Project", { workspace.onNew?() }),
                                        detail: "⌘N")
                                }
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if store.showsFirstRunHint(for: workspace.activeContextID) {
                                FirstRunHint()
                                    .padding(.bottom, 20)
                                    .transition(.opacity)
                            }
                        }
                        .animation(.easeOut(duration: 0.25), value: store.showsFirstRunHint(for: workspace.activeContextID))
                }
                .frame(minWidth: WorkspaceState.minTerminalWidth)

                if workspace.workbenchVisible, let id = workspace.activeContextID {
                    WorkbenchDivider(
                        width: $workspace.workbenchWidth,
                        available: available(in: geo.size.width) - WorkbenchDivider.grabWidth,
                        background: ghostty.config.backgroundColor,
                        titlebarHeight: workspace.titlebarHeight)
                    workbench(for: id)
                        .id(id)
                        .frame(width: WorkspaceState.clampedWorkbenchWidth(
                            workspace.workbenchWidth,
                            available: available(in: geo.size.width) - WorkbenchDivider.grabWidth))
                }
            }
        }
        // One sidebar toggle, pinned after the window buttons, so it stays put while the
        // sidebar slides in or out under it.
        .overlay(alignment: .topLeading) {
            HStack(spacing: 0) {
                Spacer().frame(width: WorkspaceState.windowButtonsWidth)
                WorkspaceRailToggle(workspace: workspace)
            }
            .frame(height: workspace.titlebarHeight)
        }
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { noteWorkingDirectory(surfacePwd) }
        .onChange(of: surfacePwd) { noteWorkingDirectory($0) }
        // Workspace: folders. Control-number can pick a workspace inside a collapsed folder.
        .onChange(of: workspace.activeContextID) { id in
            if let id { store.reveal(id) }
        }
    }

    /// The workbench's tab row over the tab on screen: the simulator for an Xcode project,
    /// then browser pages. The models outlive the panels, so a switch keeps each page
    /// loaded; the simulator pauses while hidden.
    @ViewBuilder
    private func workbench(for id: WorkspaceContext.ID) -> some View {
        let tabs = workspace.workbenchTabs(for: id)
        VStack(spacing: 0) {
            WorkbenchTabRow(workspace: workspace, id: id, tabs: tabs)
            Divider()
            if let selected = tabs.selected {
                switch selected.tab {
                case .simulator:
                    WorkbenchSimulatorPanel(
                        model: workspace.simulatorModel(for: id),
                        toolbarHeight: workspace.titlebarHeight,
                        showLog: { workspace.onShowFile?($0) })
                case .browser:
                    WorkbenchWebPanel(model: workspace.webModel(for: id, tab: selected.id), toolbarHeight: workspace.titlebarHeight)
                        .id(selected.id)
                }
            }
        }
        .environment(\.workbenchBackground, ghostty.config.backgroundColor)
    }

    /// Maps the active context to the folder its terminal is in.
    private func noteWorkingDirectory(_ pwd: String?) {
        guard let pwd, !pwd.isEmpty, let id = workspace.activeContextID else { return }
        WorkspaceStore.shared.noteWorkingDirectory(URL(fileURLWithPath: pwd, isDirectory: true), for: id)
        workspace.setNeedsSave()
    }

    /// Width shared by the terminal and the workbench.
    private func available(in total: CGFloat) -> CGFloat {
        workspace.railVisible ? total - WorkspaceState.railWidth : total
    }
}

/// Tells a new user how a terminal becomes a project. It sits over the terminal's foot
/// and lets clicks through, so the shell stays usable under it.
private struct FirstRunHint: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("Open a project folder to start")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            Text(verbatim: "cd path/to/your/project")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(.primary.opacity(PillMetrics.selected)))
            Text("It gets its own tabs and a preview.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// The context rail. Each context owns a terminal; it takes its folder and name from
/// where that terminal `cd`s.
private struct WorkspaceRail: View {
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject var store: WorkspaceStore
    /// The terminal's background, which the panel is a shade darker than.
    let background: Color

    /// The workspace or folder whose name is being edited.
    @State private var renamingID: UUID?
    @State private var draftName = ""
    @State private var hoveredID: UUID?
    @State private var iconPickerID: WorkspaceContext.ID?
    /// The row being dragged to a new place, and how far it has moved.
    @State private var draggingID: WorkspaceContext.ID?
    @State private var dragY: CGFloat = 0
    /// The folder being dragged, which carries its open workspaces along. It shares `dragY`.
    @State private var draggingGroupID: WorkspaceGroup.ID?
    @FocusState private var renameFieldFocused: Bool

    /// Rows share one height, so a drag's distance in rows says where it lands.
    private static let rowHeight: CGFloat = 26

    var body: some View {
        VStack(spacing: 0) {
            // The window buttons sit here, level with the tab strip. The sidebar toggle
            // after them is pinned over the whole workspace, so it never slides.
            Color.clear
                .frame(height: workspace.titlebarHeight)
            .background(WindowDragArea())

            // A plain stack rather than a List: a list row is clipped to its cell, so a
            // dragged row could not follow the pointer. The selection is drawn by the rows
            // in the tab strip's tinted fill, since the system highlight ignores the theme.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Projects")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 4)

                    ForEach(Array(store.rows.enumerated()), id: \.element.id) { index, line in
                        switch line {
                        case .workspace(let id, let grouped):
                            if let context = store.context(id: id) {
                                workspaceLine(context, index: index, grouped: grouped)
                            }
                        case .group(let id):
                            if let group = store.group(id: id) {
                                groupLine(group, index: index)
                            }
                        }
                    }
                }
                .padding(.bottom, 8)
            }

            Divider()

            HStack(spacing: 4) {
                Button {
                    workspace.onNew?()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(PillIconButtonStyle())
                .help("New project")
                .accessibilityLabel("New project")
                Button {
                    newGroup(containing: nil)
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .buttonStyle(PillIconButtonStyle())
                .help("New folder")
                .accessibilityLabel("New folder")
                Spacer()
            }
            // The 24pt button sits 8pt from the panel's side and bottom edges alike.
            .padding(.horizontal, 8)
            .frame(height: 40)
        }
        .background(WorkspaceRailPanel(background: background))
    }

    /// Members sit under their folder's name, past the chevron.
    private static let memberIndent: CGFloat = 18

    private func workspaceLine(_ context: WorkspaceContext, index: Int, grouped: Bool) -> some View {
        let isDragged = draggingID == context.id || inDraggedFolder(index)
        return row(for: context)
            .padding(.leading, grouped ? Self.memberIndent : 0)
            .padding(.horizontal, 12)
            .frame(height: Self.rowHeight)
            .background(rowBackground(for: context.id, lifted: draggingID == context.id))
            .contentShape(Rectangle())
            .onTapGesture { workspace.selectedContextID = context.id }
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                if renamingID != context.id { startRename(context) }
            })
            .onHover { hover(context.id, $0) }
            .contextMenu { menu(for: context) }
            .offset(y: isDragged ? dragY : CGFloat(shift(of: index)) * Self.rowHeight)
            .zIndex(isDragged ? 1 : 0)
            .animation(isDragged ? nil : .easeOut(duration: 0.15), value: shift(of: index))
            .gesture(reorderGesture(for: context.id), including: renamingID == context.id ? .subviews : .all)
            .accessibilityAddTraits(workspace.selectedContextID == context.id ? [.isButton, .isSelected] : .isButton)
    }

    /// A folder's line: a chevron and its name. Clicking it opens or closes the folder;
    /// closed, it shows the strongest mark of the workspaces inside.
    private func groupLine(_ group: WorkspaceGroup, index: Int) -> some View {
        let members = store.members(of: group.id)
        // A closed folder holding the workspace on screen reads as selected.
        let holdsSelection = group.collapsed && workspace.selectedContextID.map(members.contains) == true
        let isDragged = draggingGroupID == group.id
        return HStack(spacing: 4) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(group.collapsed ? 0 : 90))
                .frame(width: 14)
            if renamingID == group.id {
                renameField(for: group.id)
            } else {
                Text(group.name)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if group.collapsed {
                    WorkspaceRailAttention(model: workspace.attentionModel, contexts: members)
                }
            }
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
        .background(rowBackground(for: group.id, lifted: isDragged, selected: holdsSelection))
        .contentShape(Rectangle())
        .onTapGesture {
            guard renamingID != group.id else { return }
            withAnimation(.easeOut(duration: 0.12)) {
                store.setCollapsed(!group.collapsed, group: group.id)
            }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if renamingID != group.id { startRename(group) }
        })
        .onHover { hover(group.id, $0) }
        .contextMenu {
            Button("Rename") { startRename(group) }
            Divider()
            Button("Delete Folder") { store.removeGroup(id: group.id) }
        }
        .offset(y: isDragged ? dragY : CGFloat(shift(of: index)) * Self.rowHeight)
        .zIndex(isDragged ? 1 : 0)
        .animation(isDragged ? nil : .easeOut(duration: 0.15), value: shift(of: index))
        .gesture(folderReorderGesture(for: group.id), including: renamingID == group.id ? .subviews : .all)
        .help(members.isEmpty ? "Drag projects here" : "")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.name) folder")
        .accessibilityValue(group.collapsed ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isButton)
    }

    private func hover(_ id: UUID, _ inside: Bool) {
        hoveredID = inside ? id : (hoveredID == id ? nil : hoveredID)
    }

    private func renameField(for id: UUID) -> some View {
        TextField("Name", text: $draftName)
            .textFieldStyle(.plain)
            .focused($renameFieldFocused)
            .onSubmit { commitRename(id) }
            .onExitCommand { renamingID = nil }
            .onChange(of: renameFieldFocused) { focused in
                if !focused { commitRename(id) }
            }
    }

    @ViewBuilder
    private func row(for context: WorkspaceContext) -> some View {
        if renamingID == context.id {
            renameField(for: context.id)
        } else {
            HStack(spacing: 8) {
                WorkspaceIconView(context: context, name: store.displayName(of: context), iconsFolder: store.iconsFolder)
                Text(store.displayName(of: context))
                    .lineLimit(1)
                    .foregroundStyle(context.folder == nil ? .secondary : .primary)
                Spacer(minLength: 0)
                WorkspaceRailAttention(model: workspace.attentionModel, contexts: [context.id])
            }
            .help(context.folder?.path ?? "Cd into a folder to name this project")
            .popover(isPresented: Binding(
                get: { iconPickerID == context.id },
                set: { if !$0 { iconPickerID = nil } }
            ), arrowEdge: .trailing) {
                WorkspaceIconPicker(id: context.id, store: store) { iconPickerID = nil }
            }
        }
    }

    /// A squircle concentric with the 18-point icon tile (its 4.5 radius plus the ~3.5 point
    /// inset), in a tint of the text color so it takes on the terminal's theme. A row being
    /// dragged lifts off the list with a shadow.
    private func rowBackground(for id: UUID, lifted: Bool, selected: Bool = false) -> some View {
        let fill: Color = lifted || selected || workspace.selectedContextID == id ? .primary.opacity(PillMetrics.selected)
            : hoveredID == id ? .primary.opacity(PillMetrics.hover) : .clear
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return shape
            .fill(fill)
            .background(shape.fill(lifted ? background : .clear))
            .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 6, y: 2)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
    }

    /// Where the dragged row would land, from how far it has moved.
    private var dragTarget: (source: Int, target: Int)? {
        let rows = store.rows
        guard let draggingID, let source = rows.firstIndex(where: { $0.id == draggingID }) else { return nil }
        let target = WorkspaceStore.dropIndex(
            from: source, translation: dragY, rowHeight: Self.rowHeight, count: rows.count)
        return (source, target)
    }

    /// How many rows a row steps aside to make room for the one being dragged.
    private func shift(of index: Int) -> Int {
        if let drag = folderDrag {
            // Other folders step aside by the dragged folder's whole height.
            guard let block = drag.blocks.firstIndex(where: { index >= $0.start && index < $0.start + $0.count }),
                  block != drag.source else { return 0 }
            let size = drag.blocks[drag.source].count
            if block > drag.source, block <= drag.target { return -size }
            if block < drag.source, block >= drag.target { return size }
            return 0
        }
        guard let drag = dragTarget else { return 0 }
        return WorkspaceTabList<Int>.shift(of: index, source: drag.source, target: drag.target)
    }

    /// Each folder's first row and row count: its own line plus its open workspaces.
    private var folderBlocks: [(start: Int, count: Int)] {
        var blocks: [(start: Int, count: Int)] = []
        for (index, line) in store.rows.enumerated() {
            switch line {
            case .group: blocks.append((index, 1))
            case .workspace(_, let grouped): if grouped, !blocks.isEmpty { blocks[blocks.count - 1].count += 1 }
            }
        }
        return blocks
    }

    /// Where a dragged folder sits among the folders, and where it would land.
    private var folderDrag: (source: Int, target: Int, blocks: [(start: Int, count: Int)])? {
        guard let draggingGroupID,
              let source = store.groups.firstIndex(where: { $0.id == draggingGroupID }) else { return nil }
        let blocks = folderBlocks
        let target = WorkspaceStore.folderDropIndex(
            blocks: blocks, source: source, translation: dragY, rowHeight: Self.rowHeight)
        return (source, target, blocks)
    }

    /// Whether row `index` is a workspace riding along with a dragged folder.
    private func inDraggedFolder(_ index: Int) -> Bool {
        guard draggingGroupID != nil, let drag = folderDrag, drag.blocks.indices.contains(drag.source) else { return false }
        let block = drag.blocks[drag.source]
        return index >= block.start && index < block.start + block.count
    }

    /// Dragging a folder carries its open workspaces with it; the other folders slide
    /// out of its way. It only moves among folders, below the loose workspaces.
    private func folderReorderGesture(for id: WorkspaceGroup.ID) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                draggingGroupID = id
                dragY = value.translation.height
            }
            .onEnded { _ in
                let drag = folderDrag
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let drag, drag.target != drag.source {
                        store.moveGroup(id, to: drag.target)
                    }
                    draggingGroupID = nil
                    dragY = 0
                }
            }
    }

    /// Dragging a row carries it with the pointer while the others slide out of its way.
    /// Release drops it into the gap.
    private func reorderGesture(for id: WorkspaceContext.ID) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                draggingID = id
                dragY = value.translation.height
            }
            .onEnded { _ in
                let drag = dragTarget
                // The rows already stand where the move puts them, so it lands without a jump.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let drag, drag.target != drag.source {
                        store.moveWorkspace(id, toRow: drag.target)
                    }
                    draggingID = nil
                    dragY = 0
                }
            }
    }

    @ViewBuilder
    private func menu(for context: WorkspaceContext) -> some View {
        if workspace.attention.isUnread(context.id) {
            Button("Mark as Read") { workspace.attention.open(context.id) }
        } else {
            Button("Mark as Unread") { workspace.attention.markUnread(context.id) }
        }
        Divider()
        Button("Rename") { startRename(context) }
        Button("Change Icon…") { iconPickerID = context.id }
        Menu("Move to Folder") {
            ForEach(store.groups.filter { $0.id != context.groupID }) { group in
                Button(group.name) { store.setGroup(group.id, for: context.id) }
            }
            if store.groups.contains(where: { $0.id != context.groupID }) { Divider() }
            Button("New Folder") { newGroup(containing: context.id) }
        }
        if context.groupID != nil {
            Button("Remove from Folder") { store.setGroup(nil, for: context.id) }
        }
        if let folder = context.folder {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([folder])
            }
        }
        Divider()
        Button("Remove") { workspace.onRemove?(context.id) }
    }

    private func startRename(_ context: WorkspaceContext) {
        startRename(id: context.id, name: store.displayName(of: context))
    }

    private func startRename(_ group: WorkspaceGroup) {
        startRename(id: group.id, name: group.name)
    }

    private func startRename(id: UUID, name: String) {
        draftName = name
        renamingID = id
        DispatchQueue.main.async { renameFieldFocused = true }
    }

    private func commitRename(_ id: UUID) {
        guard renamingID == id else { return }
        if store.group(id: id) != nil {
            store.renameGroup(id: id, to: draftName)
        } else {
            store.rename(id: id, to: draftName)
        }
        renamingID = nil
    }

    /// Makes a folder and puts its name up for editing.
    private func newGroup(containing context: WorkspaceContext.ID?) {
        let group = store.createGroup(containing: context)
        startRename(group)
    }
}

/// What sits behind a workbench's preview and its empty states: the terminal theme's
/// background a shade darker, the same step the sidebar takes.
struct WorkbenchBackdrop: View {
    @Environment(\.workbenchBackground) private var background

    var body: some View {
        background.overlay(Color.black.opacity(0.18))
    }
}

private struct WorkbenchBackgroundKey: EnvironmentKey {
    static let defaultValue = Color(nsColor: .underPageBackgroundColor)
}

extension EnvironmentValues {
    /// The terminal theme's background color, for the workbench panels.
    var workbenchBackground: Color {
        get { self[WorkbenchBackgroundKey.self] }
        set { self[WorkbenchBackgroundKey.self] = newValue }
    }
}

/// The sidebar's background: a shade darker than the terminal, edge to edge, with a
/// hairline where it meets the terminal. Solid on purpose: glass and materials let the
/// desktop show through.
private struct WorkspaceRailPanel: View {
    let background: Color

    var body: some View {
        background
            .overlay(Color.black.opacity(0.18))
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 0.5)
            }
            .ignoresSafeArea()
    }
}

/// Shows or hides the sidebar. It stays in one place after the window buttons, open or
/// closed.
struct WorkspaceRailToggle: View {
    @ObservedObject var workspace: WorkspaceState

    var body: some View {
        Button {
            workspace.toggleRail()
        } label: {
            Image(systemName: "sidebar.left")
        }
        .buttonStyle(PillIconButtonStyle(size: PillMetrics.height(titlebar: workspace.titlebarHeight)))
        .help(workspace.railVisible ? "Hide sidebar (⌃⌘S)" : "Show sidebar (⌃⌘S)")
        .accessibilityLabel(workspace.railVisible ? "Hide sidebar" : "Show sidebar")
    }
}

/// A rail row's mark, redrawn by itself when the marks change: one workspace's, or the
/// strongest among a closed folder's members.
private struct WorkspaceRailAttention: View {
    @ObservedObject var model: WorkspaceAttentionModel
    let contexts: [WorkspaceContext.ID]

    var body: some View {
        WorkspaceRailMark(mark: model.value.mark(forAny: contexts))
    }
}

/// What a rail row or a tab shows: a dot when it needs a look, the bit spinner while an
/// agent works, the port of a dev server.
struct WorkspaceRailMark: View {
    let mark: WorkspaceAttention.Mark?

    var body: some View {
        Group {
            switch mark {
            case .waiting:
                dot(.red, size: 8)
                    .help("Waiting on you")
                    .accessibilityLabel("Waiting on you")
            case .failed:
                dot(.orange, size: 8)
                    .help("A command failed")
                    .accessibilityLabel("A command failed")
            case .unread:
                dot(.accentColor, size: 8)
                    .help("Marked as unread")
                    .accessibilityLabel("Marked as unread")
            case .server(let port):
                Text(verbatim: "\(port)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("Dev server on port \(port)")
                    .accessibilityLabel("Dev server on port \(port)")
            case .working:
                BitSpinner()
                    .help("Agent working")
                    .accessibilityLabel("Agent working")
            case .finished:
                dot(.secondary, size: 6)
                    .help("Finished while you were away")
                    .accessibilityLabel("Finished while you were away")
            case nil:
                EmptyView()
            }
        }
        .frame(minWidth: 16)
    }

    private func dot(_ color: Color, size: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/// The line between the terminal and the workbench, with a grab strip for resizing it.
private struct WorkbenchDivider: View {
    @Binding var width: CGFloat
    let available: CGFloat

    /// The terminal's background, which the grab strip continues.
    let background: Color
    /// Height of the titlebar row, where the line under the tabs runs.
    let titlebarHeight: CGFloat

    @State private var startWidth: CGFloat?
    @State private var hovering = false

    /// Width of the grab strip, line included.
    static let grabWidth: CGFloat = 7

    var body: some View {
        // The strip is laid out beside the terminal and the preview instead of over them,
        // and handled in AppKit: both neighbors are AppKit views, which win clicks over
        // SwiftUI content and reset the cursor a SwiftUI hover set.
        let active = hovering || startWidth != nil
        // The line sits against the terminal so the tab strip and the terminal's progress
        // bar run right up to it; the rest of the strip reads as the preview's margin.
        HStack(spacing: 0) {
            Rectangle()
                // Neutral on hover and drag: the accent is kept for "waiting on you".
                .fill(Color(nsColor: active ? .tertiaryLabelColor : .separatorColor))
                .frame(width: active ? 2 : 1)
            background
        }
        .frame(width: Self.grabWidth)
        // Carry the line under the tab strip and the preview toolbar across the strip.
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
                .offset(y: titlebarHeight)
        }
        .animation(.easeOut(duration: 0.12), value: active)
        .overlay(WorkbenchDividerHandle(
            onHover: { hovering = $0 },
            onDrag: { distance in
                // Start from the width on screen: the stored one can be wider than the
                // window allows, which left a dead zone.
                let start = startWidth ?? WorkspaceState.clampedWorkbenchWidth(width, available: available)
                if startWidth == nil { startWidth = start }
                width = WorkspaceState.clampedWorkbenchWidth(start - distance, available: available)
            },
            onEnd: { startWidth = nil },
            onDoubleClick: { width = WorkspaceState.minWorkbenchWidth }))
        .accessibilityLabel("Workbench divider")
    }
}

/// The divider's grab strip: shows the resize cursor over it and reports drags as the
/// distance moved since the mouse went down.
private struct WorkbenchDividerHandle: NSViewRepresentable {
    var onHover: (Bool) -> Void
    var onDrag: (CGFloat) -> Void
    var onEnd: () -> Void
    var onDoubleClick: () -> Void

    func makeNSView(context: Context) -> HandleView { HandleView() }

    func updateNSView(_ view: HandleView, context: Context) {
        view.onHover = onHover
        view.onDrag = onDrag
        view.onEnd = onEnd
        view.onDoubleClick = onDoubleClick
    }

    final class HandleView: NSView {
        var onHover: ((Bool) -> Void)?
        var onDrag: ((CGFloat) -> Void)?
        var onEnd: (() -> Void)?
        var onDoubleClick: (() -> Void)?

        private var startX: CGFloat?

        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                owner: self))
            // The strip moves under a still pointer after a drag or a resize, and tracking
            // areas only report enter and exit when the pointer moves.
            syncHover()
        }

        /// Reports whether the pointer is over the strip right now.
        private func syncHover() {
            guard let window else { return }
            let inside = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
            // Layout calls this mid-update; report after it so SwiftUI state isn't set inside it.
            DispatchQueue.main.async { [weak self] in self?.onHover?(inside) }
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                startX = nil
                onDoubleClick?()
                return
            }
            startX = event.locationInWindow.x
            NSCursor.resizeLeftRight.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let startX else { return }
            // The pointer leaves the strip as it outruns the layout; keep the cursor.
            NSCursor.resizeLeftRight.set()
            onDrag?(event.locationInWindow.x - startX)
        }

        override func mouseUp(with event: NSEvent) {
            startX = nil
            onEnd?()
            syncHover()
            window?.invalidateCursorRects(for: self)
        }
    }
}
