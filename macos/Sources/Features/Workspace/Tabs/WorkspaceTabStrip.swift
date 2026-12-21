import SwiftUI

/// The active context's terminal tabs, in the window's titlebar row.
struct WorkspaceTabStrip: View {
    @ObservedObject var workspace: WorkspaceState

    /// Space kept clear at the leading edge, for the window buttons and sidebar toggle when the rail is hidden.
    var leadingInset: CGFloat = 8

    /// Each tab's frame in the strip, for working out where a dragged tab lands.
    @State private var tabFrames: [UUID: CGRect] = [:]
    /// The tab being dragged, and how far it has moved.
    @State private var draggingID: UUID?
    @State private var dragOffset: CGFloat = 0
    /// The tab whose title is being edited in place.
    @State private var renamingID: UUID?

    private static let space = "workspaceTabStrip"

    var body: some View {
        HStack(spacing: 4) {
            if let tabs = workspace.activeTabs {
                ForEach(Array(tabs.tabs.enumerated()), id: \.element.id) { index, tab in
                    if let surface = tab.item.representative {
                        WorkspaceTabItem(
                            surface: surface,
                            position: index + 1,
                            isSelected: tab.id == tabs.selectedID,
                            tab: tab.id,
                            marks: workspace.attentionModel,
                            height: PillMetrics.height(titlebar: workspace.titlebarHeight),
                            isRenaming: Binding(
                                get: { renamingID == tab.id },
                                set: { renamingID = $0 ? tab.id : (renamingID == tab.id ? nil : renamingID) }),
                            select: { workspace.onSelectTab?(tab.id) },
                            close: { workspace.onCloseTab?(tab.id) })
                            .background(GeometryReader { geo in
                                Color.clear.preference(
                                    key: TabFramesKey.self,
                                    value: [tab.id: geo.frame(in: .named(Self.space))])
                            })
                            .shadow(color: .black.opacity(draggingID == tab.id ? 0.35 : 0), radius: 6, y: 2)
                            .offset(x: draggingID == tab.id ? dragOffset : slide(of: index, in: tabs))
                            .zIndex(draggingID == tab.id ? 1 : 0)
                            .animation(draggingID == tab.id ? nil : .easeOut(duration: 0.15), value: slide(of: index, in: tabs))
                            .gesture(reorderGesture(for: tab.id, in: tabs), including: renamingID == tab.id ? .subviews : .all)
                    }
                }
            }

            Button {
                workspace.onNewTab?()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(PillIconButtonStyle(size: PillMetrics.height(titlebar: workspace.titlebarHeight)))
            .help("New tab")
            .accessibilityLabel("New tab")

            Spacer(minLength: 0)

            Button {
                workspace.workbenchVisible.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(PillIconButtonStyle(size: PillMetrics.height(titlebar: workspace.titlebarHeight)))
            .foregroundStyle(workspace.workbenchVisible ? .primary : .secondary)
            .help(workspace.workbenchVisible ? "Hide preview (⌃⌘B)" : "Show preview (⌃⌘B)")
            .accessibilityLabel(workspace.workbenchVisible ? "Hide preview" : "Show preview")
        }
        .padding(.leading, leadingInset)
        .padding(.trailing, 8)
        .frame(height: workspace.titlebarHeight)
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(TabFramesKey.self) { tabFrames = $0 }
        .background(WindowDragArea())
    }

    private typealias Tabs = WorkspaceTabList<WorkspaceState.TerminalTab>

    /// Where the dragged tab would land, from how far it has moved.
    private func dragTarget(in tabs: Tabs) -> (source: Int, target: Int)? {
        guard let draggingID, let source = tabs.index(of: draggingID) else { return nil }
        let midXs = tabs.tabs.map { tabFrames[$0.id]?.midX ?? 0 }
        return (source, Tabs.dropIndex(midXs: midXs, source: source, translation: dragOffset))
    }

    /// How far a tab slides aside to make room for the dragged one: the dragged tab's
    /// width plus the gap between tabs.
    private func slide(of index: Int, in tabs: Tabs) -> CGFloat {
        guard let drag = dragTarget(in: tabs), let draggingID else { return 0 }
        let step = (tabFrames[draggingID]?.width ?? 0) + 4
        return CGFloat(Tabs.shift(of: index, source: drag.source, target: drag.target)) * step
    }

    /// Dragging a tab carries it along the strip while the others slide out of its way.
    /// Release drops it into the gap.
    private func reorderGesture(for id: UUID, in tabs: Tabs) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                draggingID = id
                dragOffset = value.translation.width
            }
            .onEnded { _ in
                let drag = dragTarget(in: tabs)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let drag, drag.target != drag.source { workspace.onMoveTab?(id, drag.target) }
                    draggingID = nil
                    dragOffset = 0
                }
            }
    }
}

private struct TabFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// One tab's mark, redrawn by itself when the marks change.
private struct WorkspaceTabAttention: View {
    @ObservedObject var model: WorkspaceAttentionModel
    let tab: UUID
    let bell: Bool

    var body: some View {
        WorkspaceRailMark(mark: model.tabs.mark(for: tab) ?? (bell ? .waiting : nil))
    }
}

/// One tab: the title of its focused terminal, the rail's mark for what happened in it,
/// and a close button at the far right on hover. A double click edits the title in place; an empty title
/// hands it back to the terminal.
private struct WorkspaceTabItem: View {
    @ObservedObject var surface: Ghostty.SurfaceView
    let position: Int
    let isSelected: Bool
    let tab: UUID
    let marks: WorkspaceAttentionModel
    let height: CGFloat
    @Binding var isRenaming: Bool
    let select: () -> Void
    let close: () -> Void

    @State private var hovering = false
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            // Balances the close button so the title stays centered.
            Color.clear.frame(width: 16, height: 16)

            if isRenaming {
                TextField("Title", text: $draft)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .focused($fieldFocused)
                    .onSubmit(commitRename)
                    .onExitCommand { isRenaming = false }
                    .onChange(of: fieldFocused) { focused in
                        if !focused { commitRename() }
                    }
                    .frame(maxWidth: .infinity)
            } else {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
            }

            // A bell in the tab asks for you as a notification does.
            WorkspaceTabAttention(model: marks, tab: tab, bell: surface.bell)
                .frame(height: 16)

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(PillIconButtonStyle(size: 16))
            .opacity(hovering ? 1 : 0)
            .help("Close tab")
            .accessibilityLabel("Close tab")
        }
        .font(.callout)
        .foregroundStyle(isSelected ? .primary : .secondary)
        .padding(.horizontal, 8)
        .frame(minWidth: 96, maxWidth: 200, minHeight: height, maxHeight: height)
        .background(
            Capsule()
                .fill(isSelected ? Color.primary.opacity(PillMetrics.selected) : hovering ? Color.primary.opacity(PillMetrics.hover) : .clear))
        .contentShape(Capsule())
        .onTapGesture(perform: select)
        // Alongside the single tap so selecting a tab doesn't wait out the double-click interval.
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if !isRenaming { startRename() }
        })
        .onHover { hovering = $0 }
        .help(position <= 9 ? "\(title) (⌘\(position))" : title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var title: String {
        surface.title.isEmpty ? "Terminal" : surface.title
    }

    private func startRename() {
        draft = surface.titleOverride ?? surface.title
        isRenaming = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    private func commitRename() {
        guard isRenaming else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        surface.titleOverride = trimmed.isEmpty ? nil : trimmed
        isRenaming = false
    }
}

/// Empty titlebar space: dragging moves the window, a double click zooms it.
/// Workspace windows are not movable by the system, so tabs and the divider in the
/// titlebar row get their own drags; this lets the window move for the length of one drag.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                window.performZoom(nil)
                return
            }
            // `performDrag` runs until the mouse is released.
            let wasMovable = window.isMovable
            window.isMovable = true
            window.performDrag(with: event)
            window.isMovable = wasMovable
        }
    }
}
