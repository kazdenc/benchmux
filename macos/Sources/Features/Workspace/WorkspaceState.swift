import AppKit
import Combine
import Foundation
import SwiftUI

/// Per-window workspace state: panel layout, which context the terminal shows, and every
/// context's terminal tabs. Tabs that are not on screen keep running.
final class WorkspaceState: ObservableObject {
    /// Height of the window's titlebar row, which the tab strip fills.
    @Published var titlebarHeight: CGFloat = 28

    /// Whether the context rail is visible.
    @Published var railVisible: Bool = true

    /// Whether the workbench is shown, per context. Contexts not listed start with it hidden;
    /// Control-Command-B shows it.
    @Published private var workbenchShown: [WorkspaceContext.ID: Bool] = [:]

    /// Whether the active context shows its workbench.
    var workbenchVisible: Bool {
        get {
            guard let id = activeContextID else { return false }
            return workbenchShown[id] ?? false
        }
        set {
            guard let id = activeContextID else { return }
            workbenchShown[id] = newValue
        }
    }

    // MARK: Workbench tabs

    /// Each context's workbench tabs. Not published: a context's tabs are made the first
    /// time a view asks for them, which must not count as a change. Changes go through
    /// `changeWorkbenchTabs`, which announces them.
    private var workbenchTabs: [WorkspaceContext.ID: WorkbenchTabs] = [:]

    /// A context's workbench tabs, made from what its project holds the first time.
    func workbenchTabs(for id: WorkspaceContext.ID) -> WorkbenchTabs {
        let context = WorkspaceStore.shared.context(id: id)
        var tabs = workbenchTabs[id]
            ?? WorkbenchTabs(sides: context?.workbenchSides ?? [.browser], previewURL: context?.previewURL)
        tabs.reconcile(hasXcode: context?.hasXcode ?? false)
        if workbenchTabs[id] != tabs { workbenchTabs[id] = tabs }
        return tabs
    }

    private func changeWorkbenchTabs(_ id: WorkspaceContext.ID, _ change: (inout WorkbenchTabs) -> Void) {
        var tabs = workbenchTabs(for: id)
        change(&tabs)
        guard workbenchTabs[id] != tabs else { return }
        objectWillChange.send()
        workbenchTabs[id] = tabs
        // Saved with the window, and not a published field the save listens to.
        saveRequests.send()
        // Closed tabs let go of their pages.
        let kept = Set(tabs.entries.map(\.id))
        for tab in browserOwners.filter({ $0.value == id && !kept.contains($0.key) }).map(\.key) {
            browserModels[tab] = nil
            browserOwners[tab] = nil
        }
    }

    /// Shows a workbench tab, and the workbench when it is the context on screen.
    func selectWorkbenchTab(_ tab: UUID, for id: WorkspaceContext.ID) {
        changeWorkbenchTabs(id) { $0.select(tab) }
        revealWorkbench(for: id)
    }

    /// Shows the simulator tab. Returns false when the project has none.
    @discardableResult
    func selectSimulatorTab(for id: WorkspaceContext.ID) -> Bool {
        guard workbenchTabs(for: id).hasSimulator else { return false }
        changeWorkbenchTabs(id) { $0.selectSimulator() }
        revealWorkbench(for: id)
        return true
    }

    func selectNeighborWorkbenchTab(offset: Int, for id: WorkspaceContext.ID) {
        changeWorkbenchTabs(id) { $0.selectNeighbor(offset: offset) }
        revealWorkbench(for: id)
    }

    /// Adds a browser tab after the selected one, at `url` or empty, and shows it.
    @discardableResult
    func addBrowserTab(for id: WorkspaceContext.ID, url: URL? = nil) -> UUID {
        var added = UUID()
        changeWorkbenchTabs(id) { added = $0.addBrowser(url) }
        revealWorkbench(for: id)
        return added
    }

    func closeWorkbenchTab(_ tab: UUID, for id: WorkspaceContext.ID) {
        changeWorkbenchTabs(id) { $0.close(tab) }
    }

    /// Opens a link in a browser tab: the one on screen, else the first. Returns false
    /// when the workbench has no browser tab, so the link goes to the default browser.
    @discardableResult
    func openInBrowserTab(_ url: URL, for id: WorkspaceContext.ID) -> Bool {
        let tabs = workbenchTabs(for: id)
        let target = tabs.selected?.tab.isBrowser == true ? tabs.selected : tabs.browsers.first
        guard let target else { return false }
        selectWorkbenchTab(target.id, for: id)
        webModel(for: id, tab: target.id).load(url)
        return true
    }

    private func revealWorkbench(for id: WorkspaceContext.ID) {
        if id == activeContextID, !workbenchVisible { workbenchVisible = true }
    }

    /// Each browser tab's page, made the first time it shows, and the context it belongs to.
    private var browserModels: [UUID: WorkbenchWebModel] = [:]
    private var browserOwners: [UUID: WorkspaceContext.ID] = [:]

    func webModel(for id: WorkspaceContext.ID, tab: UUID) -> WorkbenchWebModel {
        if let model = browserModels[tab] { return model }
        let entry = workbenchTabs(for: id).entries.first { $0.id == tab }
        var url: URL?
        if case .browser(let saved) = entry?.tab { url = saved }
        let model = WorkbenchWebModel(url: url)
        model.onLoad = { [weak self] url in self?.noteLoad(url, tab: tab, context: id) }
        model.onNewWindow = { [weak self] url in self?.addBrowserTab(for: id, url: url) }
        browserModels[tab] = model
        browserOwners[tab] = id
        return model
    }

    /// Remembers the page a tab loaded. The first browser tab's page is also the
    /// context's preview address, which older builds read.
    private func noteLoad(_ url: URL, tab: UUID, context id: WorkspaceContext.ID) {
        changeWorkbenchTabs(id) { $0.setURL(url, for: tab) }
        if workbenchTabs(for: id).browsers.first?.id == tab {
            WorkspaceStore.shared.setPreviewURL(url, for: id)
        }
    }

    /// Each Xcode context's simulator view, made the first time its workbench shows.
    private var simulatorModels: [WorkspaceContext.ID: WorkbenchSimulatorModel] = [:]

    func simulatorModel(for id: WorkspaceContext.ID) -> WorkbenchSimulatorModel {
        if let model = simulatorModels[id] { return model }
        let context = WorkspaceStore.shared.context(id: id)
        let model = WorkbenchSimulatorModel(
            folder: context?.folder, savedName: context?.simulatorName, savedScheme: context?.schemeName)
        model.onPick = { name in WorkspaceStore.shared.setSimulatorName(name, for: id) }
        model.build.onPickScheme = { name in WorkspaceStore.shared.setSchemeName(name, for: id) }
        simulatorModels[id] = model
        return model
    }

    /// The dev server address last seen in each context's terminals.
    private var devServers: [WorkspaceContext.ID: URL] = [:]

    /// Takes what a look at the terminals of `scanned` contexts found. An address that just
    /// appeared goes to the context's preview when the preview has nothing to show.
    /// Returns the contexts whose preview loaded one.
    @discardableResult
    func noteDevServers(scanned: [WorkspaceContext.ID], detected: [WorkspaceContext.ID: URL]) -> [WorkspaceContext.ID] {
        var loaded: [WorkspaceContext.ID] = []
        for id in scanned {
            let previous = devServers[id]
            devServers[id] = detected[id]
            let port = detected[id].map { $0.port ?? ($0.scheme == "https" ? 443 : 80) }
            if attention.servers[id] != port { attention.servers[id] = port }
            guard let url = detected[id], url != previous,
                  let tab = workbenchTabs(for: id).browsers.first else { continue }
            let model = webModel(for: id, tab: tab.id)
            guard WorkbenchURL.shouldAdoptDevServer(address: model.address, failed: model.failure != nil) else {
                continue
            }
            model.load(url)
            loaded.append(id)
        }
        return loaded
    }

    /// Drops a removed context's web preview and simulator view.
    func forgetWebModel(for id: WorkspaceContext.ID) {
        attention.forget(id)
        devServers[id] = nil
        for tab in browserOwners.filter({ $0.value == id }).map(\.key) {
            browserModels[tab] = nil
            browserOwners[tab] = nil
        }
        workbenchTabs[id] = nil
        simulatorModels[id]?.pause()
        simulatorModels[id] = nil
        workbenchShown[id] = nil
    }

    /// Workbench width in points, kept between `minWorkbenchWidth` and the space the
    /// terminal leaves free.
    @Published var workbenchWidth: CGFloat = 420

    /// The context selected in the rail. Setting it asks the window to switch.
    @Published var selectedContextID: WorkspaceContext.ID? {
        didSet {
            guard let selectedContextID, selectedContextID != activeContextID else { return }
            onSelect?(selectedContextID)
        }
    }

    /// The context whose terminal the window shows. Nil when every workspace is closed and
    /// the window shows its empty state.
    @Published private(set) var activeContextID: WorkspaceContext.ID?

    /// Each context's terminal tabs in this window. The selected tab of the active
    /// context is the one on screen; its entry follows the window's split tree.
    @Published var terminals: [WorkspaceContext.ID: WorkspaceTabList<TerminalTab>] = [:]

    /// Set by the window controller to perform a switch.
    var onSelect: ((WorkspaceContext.ID) -> Void)?

    /// Set by the window controller to add a context and switch to it.
    var onNew: (() -> Void)?

    /// Set by the window controller to remove a context and end its shells.
    var onRemove: ((WorkspaceContext.ID) -> Void)?

    /// Set by the window controller to show one of the active context's tabs.
    var onSelectTab: ((UUID) -> Void)?

    /// Set by the window controller to add a tab to the active context.
    var onNewTab: (() -> Void)?

    /// Set by the window controller to close one of the active context's tabs.
    var onCloseTab: ((UUID) -> Void)?

    /// Set by the window controller to move one of the active context's tabs to an index.
    var onMoveTab: ((UUID, Int) -> Void)?

    /// Set by the window controller to page through a file in a new tab.
    var onShowFile: ((URL) -> Void)?

    /// Contexts that need a look, and contexts with a command running.
    /// Published by `attentionModel`, which the marks observe, and not by this object: a
    /// mark that changes does not redraw the window.
    var attention: WorkspaceAttention {
        get { attentionModel.value }
        set { attentionModel.value = newValue }
    }

    /// The same marks for each terminal tab, keyed by tab, for the tab strip.
    var tabAttention: WorkspaceAttention {
        get { attentionModel.tabs }
        set { attentionModel.tabs = newValue }
    }

    let attentionModel = WorkspaceAttentionModel()

    /// The tab on screen: the selected tab of the context on screen.
    var activeTabID: UUID? { activeTabs?.selectedID }

    /// Terminals in hidden tabs, which have been told to stop drawing.
    var parking = WorkspaceParking()

    /// Notification observers that live as long as the window.
    var observers: [NSObjectProtocol] = []

    /// Polls which contexts have a command running.
    var runningTimer: Timer?

    /// Which agent each pane was last found to run.
    var agentCache = WorkspaceAgentCache()

    /// Whether a scan is still asking the system about processes.
    var scanning = false

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        runningTimer?.invalidate()
    }

    // MARK: Restore

    /// Saved tabs of contexts not opened yet in this window. Their shells start when the
    /// context is first shown.
    private(set) var pendingTabs: [WorkspaceContext.ID: WorkspaceSnapshot.Tabs] = [:]

    private var snapshotURL: URL?
    private var saveCancellable: AnyCancellable?
    private let saveRequests = PassthroughSubject<Void, Never>()

    /// Applies a saved window: panels now, tabs as each context is opened.
    func restore(_ snapshot: WorkspaceSnapshot) {
        railVisible = snapshot.railVisible
        workbenchWidth = max(CGFloat(snapshot.workbenchWidth), Self.minWorkbenchWidth)
        workbenchShown = snapshot.workbenchShown
        workbenchTabs = snapshot.workbenchTabs
        pendingTabs = Dictionary(snapshot.tabs.map { ($0.context, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Hands over a context's saved tabs, once.
    func takePendingTabs(for id: WorkspaceContext.ID) -> WorkspaceSnapshot.Tabs? {
        pendingTabs.removeValue(forKey: id)
    }

    /// The window as it stands. `order` lists the contexts worth saving, in rail order;
    /// `encode` turns a tab into its saved form, or nil to leave it out; `agents` names
    /// the agents its panes are running.
    func snapshot(
        order: [WorkspaceContext.ID],
        encode: (TerminalTab) -> Data?,
        agents: (TerminalTab) -> [WorkspacePaneAgent] = { _ in [] }
    ) -> WorkspaceSnapshot {
        var snapshot = WorkspaceSnapshot(
            activeContext: activeContextID,
            railVisible: railVisible,
            workbenchWidth: Double(workbenchWidth),
            workbenchShown: workbenchShown.filter { order.contains($0.key) },
            workbenchTabs: workbenchTabs.filter { order.contains($0.key) })
        for id in order {
            if let list = terminals[id], !list.isEmpty {
                var trees: [Data] = []
                var running: [WorkspacePaneAgent] = []
                var selected = 0
                for tab in list.tabs {
                    guard let data = encode(tab.item) else { continue }
                    if tab.id == list.selectedID { selected = trees.count }
                    trees.append(data)
                    running += agents(tab.item)
                }
                if !trees.isEmpty {
                    snapshot.tabs.append(.init(context: id, trees: trees, selected: selected, agents: running))
                }
            } else if let pending = pendingTabs[id] {
                snapshot.tabs.append(pending)
            }
        }
        return snapshot
    }

    /// Saves the window a moment after each change to something the file holds, and when
    /// the app quits. Attention marks and the titlebar's height are not in the file and ask
    /// for nothing. `write` gets true for the save at quit, which must finish before it returns.
    func startSaving(
        to url: URL,
        debounce: TimeInterval = 1,
        write: @escaping (WorkspaceState, URL, Bool) -> Void
    ) {
        snapshotURL = url
        // A published value is sent once on subscribing; only changes after that count.
        let saved: [AnyPublisher<Void, Never>] = [
            $railVisible.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $workbenchWidth.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $workbenchShown.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $activeContextID.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $terminals.dropFirst().map { _ in }.eraseToAnyPublisher(),
            saveRequests.eraseToAnyPublisher(),
        ]
        saveCancellable = Publishers.MergeMany(saved)
            .debounce(for: .seconds(debounce), scheduler: RunLoop.main)
            .sink { [weak self] in
                guard let self else { return }
                write(self, url, false)
            }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            write(self, url, true)
        })
    }

    /// Asks for a save after a change this object does not publish, such as a `cd`.
    func setNeedsSave() {
        saveRequests.send()
    }

    /// Marks the context that holds the surface as waiting on you, unless it is on screen.
    func noteWaiting(from surface: Ghostty.SurfaceView) {
        guard let location = location(of: surface) else { return }
        attention.noteWaiting(location.context, active: activeContextID)
        tabAttention.noteWaiting(location.tab, active: activeTabID)
    }

    /// Marks the context that holds the surface as finished or failed, unless it is on screen.
    func noteFinished(from surface: Ghostty.SurfaceView, exitCode: Int) {
        guard let location = location(of: surface) else { return }
        attention.noteFinished(location.context, exitCode: exitCode, active: activeContextID)
        tabAttention.noteFinished(location.tab, exitCode: exitCode, active: activeTabID)
    }

    /// A digest of each agent pane's visible text at the last look.
    private var agentText: [UUID: Int] = [:]

    /// Takes the visible text of every agent pane, keyed by pane, with the context and tab
    /// that hold it. A context or tab is working while any of its agent panes changed since
    /// the last look: a working agent's status line ticks every second, an idle one sits still.
    func noteAgentPanes(_ panes: [AgentPane]) {
        var digests: [UUID: Int] = [:]
        var working: Set<WorkspaceContext.ID> = []
        var workingTabs: Set<UUID> = []
        for pane in panes {
            let digest = pane.text.hashValue
            digests[pane.pane] = digest
            if let previous = agentText[pane.pane], previous != digest {
                working.insert(pane.context)
                workingTabs.insert(pane.tab)
            }
        }
        agentText = digests
        if attention.working != working { attention.working = working }
        if tabAttention.working != workingTabs { tabAttention.working = workingTabs }
    }

    /// Clears what happened in a tab while it was away, once it is on screen.
    func openTab(_ id: UUID?) {
        guard let id else { return }
        tabAttention.open(id)
    }

    /// One agent pane's visible text, with where it sits.
    struct AgentPane {
        var context: WorkspaceContext.ID
        var tab: UUID
        var pane: UUID
        var text: String
    }

    struct TerminalTab {
        var tree: SplitTree<Ghostty.SurfaceView>
        var focused: Ghostty.SurfaceView?

        /// The surface whose title and bell the tab strip shows.
        var representative: Ghostty.SurfaceView? {
            if let focused, tree.contains(focused) { return focused }
            return tree.first { _ in true }
        }
    }

    /// The active context's tabs.
    var activeTabs: WorkspaceTabList<TerminalTab>? {
        activeContextID.flatMap { terminals[$0] }
    }

    /// Finds the context and tab that hold a surface.
    func location(of surface: Ghostty.SurfaceView) -> (context: WorkspaceContext.ID, tab: UUID)? {
        for (context, list) in terminals {
            if let tab = list.tabs.first(where: { $0.item.tree.contains(surface) }) {
                return (context, tab.id)
            }
        }
        return nil
    }

    /// Whether any tab in this window still runs a process that asks before closing.
    var needsConfirmClose: Bool {
        terminals.values.contains { list in
            list.tabs.contains { $0.item.tree.contains { $0.needsConfirmQuit } }
        }
    }

    /// Records the split tree and focus of the tab on screen.
    func recordActiveTab(tree: SplitTree<Ghostty.SurfaceView>, focused: Ghostty.SurfaceView?) {
        guard let context = activeContextID, let tab = terminals[context]?.selectedID else { return }
        terminals[context]?.update(tab) { item in
            item.tree = tree
            if let focused, tree.contains(focused) { item.focused = focused }
        }
    }

    /// Records the context now on screen and moves the rail selection to it.
    func activate(_ id: WorkspaceContext.ID) {
        activeContextID = id
        attention.open(id)
        openTab(terminals[id]?.selectedID)
        if selectedContextID != id { selectedContextID = id }
    }

    /// Shows the empty state: no workspace is on screen and none is selected.
    func deactivate() {
        activeContextID = nil
        selectedContextID = nil
    }

    /// The sidebar slides in and out, as system sidebars do.
    func toggleRail() {
        withAnimation(.easeInOut(duration: 0.2)) { railVisible.toggle() }
    }

    static let railWidth: CGFloat = 216
    /// Room the close, minimize and zoom buttons take at the leading edge.
    static let windowButtonsWidth: CGFloat = 80
    /// Corner radius for floating panels, such as the simulator's controls.
    static let railCornerRadius: CGFloat = 12
    /// An iPhone's width in points, so a phone-sized page fits. Double-clicking the
    /// divider snaps the workbench to it.
    static let minWorkbenchWidth: CGFloat = 375
    static let minTerminalWidth: CGFloat = 320

    /// Clamp a proposed workbench width so neither the workbench nor the terminal gets
    /// narrower than its minimum, given the width available to both.
    static func clampedWorkbenchWidth(_ proposed: CGFloat, available: CGFloat) -> CGFloat {
        let upper = max(minWorkbenchWidth, available - minTerminalWidth)
        return min(max(proposed, minWorkbenchWidth), upper)
    }
}
