import AppKit
import GhosttyKit

extension TerminalController {
    /// Builds this window's workspace state. A window opened from another workspace
    /// window joins that window's active context; otherwise it starts a new context.
    /// The window's first split tree becomes that context's first tab.
    func makeWorkspace() -> WorkspaceState {
        let state = WorkspaceState()
        let store = WorkspaceStore.shared

        // The only workspace window picks up where the last one left off.
        let isOnlyWindow = !TerminalController.all.contains { $0 !== self && $0.workspaceIfLoaded != nil }
        let snapshotURL = WorkspaceSnapshot.defaultFileURL()
        let saved = isOnlyWindow
            ? WorkspaceSnapshot.load(from: snapshotURL)?.pruned(to: Set(store.contexts.map(\.id)))
            : nil

        if let saved, let active = saved.activeContext {
            state.restore(saved)
            state.activate(active)
            if let tabs = restoredWorkspaceTabs(for: active, in: state), let tab = tabs.selected?.item {
                // The window's first terminal gives way to the saved tabs.
                state.terminals[active] = tabs
                DispatchQueue.main.async { [weak self] in self?.show(tab) }
            } else {
                state.terminals[active] = firstWorkspaceTabs()
            }
        } else {
            let inherited = (NSApp.keyWindow?.windowController as? TerminalController)?
                .workspaceIfLoaded?.activeContextID
            let id = store.context(id: inherited)?.id ?? store.create().id
            state.activate(id)
            state.terminals[id] = firstWorkspaceTabs()
        }

        let writer = WorkspaceSnapshotWriter()
        // Sorted keys give a tab the same bytes each time, so an unchanged window is not rewritten.
        let treeEncoder = JSONEncoder()
        treeEncoder.outputFormatting = [.sortedKeys]
        state.startSaving(to: snapshotURL) { state, url, quitting in
            let store = WorkspaceStore.shared
            let snapshot = state.snapshot(
                order: store.contexts.filter { $0.folder != nil }.map(\.id),
                encode: { try? treeEncoder.encode($0.tree) },
                agents: { tab in
                    tab.tree.compactMap { surface in
                        surface.surfaceModel?.foregroundPID.flatMap { pid in
                            // The scan keeps these answers fresh; the last save asks again.
                            quitting
                                ? WorkspaceAgents.agent(forForeground: pid, pane: surface.id)
                                : state.agentCache.agent(pane: surface.id, pid: pid)
                        }
                    }
                })
            writer.write(snapshot, to: url, wait: quitting)
        }

        state.onSelect = { [weak self] id in self?.switchWorkspaceContext(to: id) }
        state.onNew = { [weak self] in self?.newWorkspaceContext() }
        state.onRemove = { [weak self] id in self?.removeWorkspaceContext(id) }
        state.onSelectTab = { [weak self] id in self?.selectWorkspaceTab(id) }
        state.onNewTab = { [weak self] in self?.newWorkspaceTab() }
        state.onCloseTab = { [weak self] id in self?.closeWorkspaceTab(id) }
        state.onMoveTab = { [weak self] id, index in self?.moveWorkspaceTab(id, to: index) }
        state.onShowFile = { [weak self] url in self?.showFileInWorkspaceTab(url) }

        state.observers.append(NotificationCenter.default.addObserver(
            forName: Ghostty.Notification.ghosttyCloseSurface,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let surface = notification.object as? Ghostty.SurfaceView else { return }
            self?.workspaceSurfaceDidClose(surface)
        })

        for name in [Notification.Name.ghosttyBellDidRing, .workspaceSurfaceDidNotify] {
            state.observers.append(NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak state] notification in
                guard let surface = notification.object as? Ghostty.SurfaceView else { return }
                state?.noteWaiting(from: surface)
            })
        }
        state.observers.append(NotificationCenter.default.addObserver(
            forName: .workspaceCommandDidFinish,
            object: nil,
            queue: .main
        ) { [weak state] notification in
            guard let surface = notification.object as? Ghostty.SurfaceView else { return }
            let exitCode = notification.userInfo?[WorkspaceAttention.exitCodeKey] as? Int ?? -1
            state?.noteFinished(from: surface, exitCode: exitCode)
        })

        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            state.observers.append(NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self, weak state] _ in
                guard let state else { return }
                self?.scheduleWorkspaceScan(in: state)
            })
        }
        scheduleWorkspaceScan(in: state)
        return state
    }

    /// The workspace, without creating it as a side effect.
    var workspaceIfLoaded: WorkspaceState? {
        workspaceStorage
    }

    // MARK: Contexts

    /// Shows the context's selected tab. The current tabs keep running. A context without
    /// tabs in this window gets a new one in its folder.
    func switchWorkspaceContext(to id: WorkspaceContext.ID, baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        let state = workspace
        guard id != state.activeContextID else { return }

        state.recordActiveTab(tree: surfaceTree, focused: focusedSurface)
        state.activate(id)

        if let tab = state.terminals[id]?.selected?.item {
            show(tab)
        } else if let tabs = restoredWorkspaceTabs(for: id, in: state), let tab = tabs.selected?.item {
            state.terminals[id] = tabs
            show(tab)
        } else {
            addWorkspaceTab(folder: WorkspaceStore.shared.context(id: id)?.folder, baseConfig: baseConfig)
        }
    }

    /// Adds an empty context and switches to its new terminal, in the home folder. The
    /// folder is set outright: left unset, the terminal starts where the last one was.
    func newWorkspaceContext(baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        let context = WorkspaceStore.shared.create()
        var config = baseConfig ?? Ghostty.SurfaceConfiguration()
        config.workingDirectory = FileManager.default.homeDirectoryForCurrentUser.path
        switchWorkspaceContext(to: context.id, baseConfig: config)
    }

    /// Removes the context and ends its shells in this window. When it is on screen the
    /// window first switches to another context, or to a new empty one.
    func removeWorkspaceContext(_ id: WorkspaceContext.ID) {
        let state = workspace
        let store = WorkspaceStore.shared

        if state.activeContextID == id {
            if let next = WorkspaceStore.neighbor(of: id, in: store.contexts.map(\.id)) {
                switchWorkspaceContext(to: next)
            } else {
                showEmptyWorkspace()
            }
        }

        state.terminals[id] = nil
        state.forgetWebModel(for: id)
        store.remove(id: id)
    }

    /// Selects the context at a 1-based position in the rail.
    func selectWorkspaceContext(position: Int) {
        let contexts = WorkspaceStore.shared.contexts
        guard position >= 1, position <= contexts.count else { return }
        switchWorkspaceContext(to: contexts[position - 1].id)
    }

    // MARK: Tabs

    /// Adds a tab to the active context after the selected one and shows it.
    func newWorkspaceTab(baseConfig: Ghostty.SurfaceConfiguration? = nil) {
        // With no workspace open, a new tab needs a workspace to live in.
        guard workspace.activeContextID != nil else { return newWorkspaceContext(baseConfig: baseConfig) }
        let folder = workspace.activeContextID.flatMap { WorkspaceStore.shared.context(id: $0)?.folder }
        workspace.recordActiveTab(tree: surfaceTree, focused: focusedSurface)
        addWorkspaceTab(folder: folder, baseConfig: baseConfig)
    }

    /// Pages through a file, from its end, in a new tab that closes when the pager quits.
    func showFileInWorkspaceTab(_ url: URL) {
        var config = Ghostty.SurfaceConfiguration()
        config.command = "/usr/bin/less +G '\(url.path)'"
        newWorkspaceTab(baseConfig: config)
    }

    func selectWorkspaceTab(_ id: UUID) {
        let state = workspace
        guard let context = state.activeContextID, state.terminals[context]?.selectedID != id else { return }
        state.recordActiveTab(tree: surfaceTree, focused: focusedSurface)
        state.terminals[context]?.select(id)
        state.openTab(id)
        if let tab = state.terminals[context]?.selected?.item { show(tab) }
    }

    /// Moves one of the active context's tabs, as dragging it in the tab strip does.
    func moveWorkspaceTab(_ id: UUID, to index: Int) {
        guard let context = workspace.activeContextID else { return }
        workspace.terminals[context]?.move(id, to: index)
        workspace.setNeedsSave()
    }

    /// Opens a web link clicked in this window's terminal in the workspace's preview, and
    /// shows the preview. Returns false when the link should go to the browser instead:
    /// it is not a web address, or the workspace has no browser tab.
    func openInWorkspacePreview(_ url: URL, from surface: Ghostty.SurfaceView) -> Bool {
        guard WorkbenchURL.opensInPreview(url),
              let state = workspaceIfLoaded,
              let context = state.activeContextID,
              surfaceTree.contains(surface) else { return false }
        return state.openInBrowserTab(url, for: context)
    }

    /// Closes one of the active context's tabs, asking first when a process still runs.
    func closeWorkspaceTab(_ id: UUID, withConfirmation: Bool = true) {
        let state = workspace
        guard let context = state.activeContextID,
              let tab = state.terminals[context]?.tabs.first(where: { $0.id == id }) else { return }
        let isOnScreen = state.terminals[context]?.selectedID == id
        let tree = isOnScreen ? surfaceTree : tab.item.tree

        let close = { [weak self] in
            guard let self else { return }
            if isOnScreen {
                if !self.removeActiveWorkspaceTab() { self.closeWindowImmediately() }
            } else {
                self.workspace.terminals[context]?.remove(id)
            }
        }

        guard withConfirmation, tree.contains(where: { $0.needsConfirmQuit }) else {
            close()
            return
        }
        confirmClose(
            messageText: "Close Tab?",
            informativeText: "The terminal still has a running process. If you close the tab the process will be killed.",
            completion: close)
    }

    /// Closes the tab on screen, or the window when it holds the last tab.
    func closeActiveWorkspaceTab(withConfirmation: Bool) {
        guard let id = workspace.activeTabs?.selectedID else {
            closeWindowImmediately()
            return
        }
        closeWorkspaceTab(id, withConfirmation: withConfirmation)
    }

    /// Handles a `goto_tab` action within the active context. Returns false when the
    /// workspace has no tabs to act on.
    func workspaceGotoTab(_ notification: Notification) -> Bool {
        guard let context = workspace.activeContextID, var tabs = workspace.terminals[context] else { return false }
        guard let value = notification.userInfo?[Ghostty.Notification.GotoTabKey] as? ghostty_action_goto_tab_e else {
            return true
        }

        switch value.rawValue {
        case GHOSTTY_GOTO_TAB_PREVIOUS.rawValue: tabs.selectNeighbor(offset: -1)
        case GHOSTTY_GOTO_TAB_NEXT.rawValue: tabs.selectNeighbor(offset: 1)
        case GHOSTTY_GOTO_TAB_LAST.rawValue: tabs.selectLast()
        default: tabs.select(position: Int(value.rawValue))
        }
        if let id = tabs.selectedID { selectWorkspaceTab(id) }
        return true
    }

    /// Handles a `move_tab` action within the active context.
    func workspaceMoveTab(_ notification: Notification) -> Bool {
        guard let context = workspace.activeContextID, workspace.terminals[context] != nil else { return false }
        if let action = notification.userInfo?[Notification.Name.GhosttyMoveTabKey] as? Ghostty.Action.MoveTab {
            workspace.terminals[context]?.moveSelected(by: action.amount)
        }
        return true
    }

    // MARK: Lifecycle hooks

    /// Called after every change to the split tree on screen.
    func workspaceTreeDidChange(to tree: SplitTree<Ghostty.SurfaceView>) {
        if !tree.isEmpty {
            workspaceIfLoaded?.recordActiveTab(tree: tree, focused: focusedSurface)
        }
        parkHiddenWorkspaceSurfaces(onScreen: tree)
    }

    /// Tells terminals that left the screen to stop drawing, and the ones that came back
    /// to start again. Their shells run either way.
    private func parkHiddenWorkspaceSurfaces(onScreen tree: SplitTree<Ghostty.SurfaceView>) {
        guard let state = workspaceIfLoaded else { return }
        var views: [UUID: Ghostty.SurfaceView] = [:]
        for list in state.terminals.values {
            for tab in list.tabs {
                for view in tab.item.tree { views[view.id] = view }
            }
        }
        var onScreen: Set<UUID> = []
        for view in tree {
            views[view.id] = view
            onScreen.insert(view.id)
        }

        let change = state.parking.update(all: Set(views.keys), onScreen: onScreen)
        let windowVisible = window?.occlusionState.contains(.visible) ?? false
        for (ids, visible) in [(change.park, false), (change.unpark, windowVisible)] {
            for id in ids {
                guard let view = views[id], let surface = view.surface else { continue }
                ghostty_surface_set_occlusion(surface, visible)
                view.isWindowVisible = visible
            }
        }
    }

    /// Called when the tree on screen lost its last surface. Returns true when another
    /// tab took its place and the window should stay open.
    func workspaceTreeDidEmpty() -> Bool {
        // The empty state has no terminal by design.
        guard workspace.activeContextID != nil else { return true }
        return removeActiveWorkspaceTab()
    }

    /// Leaves the window open with no workspace on screen; the terminal area shows the
    /// empty state with a button for a new workspace.
    func showEmptyWorkspace() {
        workspace.recordActiveTab(tree: surfaceTree, focused: focusedSurface)
        workspace.deactivate()
        surfaceTree = .init()
        workspace.setNeedsSave()
    }

    /// Whether this window owns the surface, on screen or in a hidden tab.
    func workspaceOwns(_ surface: Ghostty.SurfaceView) -> Bool {
        workspaceIfLoaded?.location(of: surface) != nil
    }

    /// How many tabs the surface's context has in its window. Tab actions such as
    /// `goto_tab` only claim their key when there is more than one.
    static func workspaceTabCount(for surface: Ghostty.SurfaceView) -> Int {
        guard let controller = BaseTerminalController.controller(owning: surface) as? TerminalController,
              let state = controller.workspaceIfLoaded,
              let context = state.location(of: surface)?.context else { return 0 }
        return state.terminals[context]?.tabs.count ?? 0
    }

    /// Shows the tab that holds the surface, switching context if needed.
    func revealWorkspaceSurface(_ surface: Ghostty.SurfaceView) {
        guard !surfaceTree.contains(surface), let state = workspaceIfLoaded,
              let location = state.location(of: surface) else { return }
        switchWorkspaceContext(to: location.context)
        selectWorkspaceTab(location.tab)
    }

    // MARK: Private

    /// Reads the panes with a command running, for the rail. Agent panes say whether their
    /// agent is working. Other panes in web contexts are searched for a dev server's
    /// address; agent panes are skipped there, since their text is full of addresses that
    /// are talk, not servers.
    ///
    /// Asking the system which program a pane runs happens off the main thread, and only
    /// when `WorkspaceAgentCache` has no fresh answer. The panes' text is read back here:
    /// a surface can close at any moment on the main thread, so it is only touched on it.
    private func scanWorkspaceTerminals() {
        guard let state = workspaceIfLoaded, !state.scanning else { return }
        let store = WorkspaceStore.shared
        var scanned: [WorkspaceContext.ID] = []
        var panes: [(context: WorkspaceContext.ID, tab: UUID, isWeb: Bool, surface: Ghostty.SurfaceView, pid: Int?)] = []

        for (id, list) in state.terminals {
            let isWeb = store.context(id: id)?.hasWeb == true
            if isWeb { scanned.append(id) }
            for tab in list.tabs {
                for surface in tab.item.tree where surface.needsConfirmQuit {
                    panes.append((id, tab.id, isWeb, surface, surface.surfaceModel?.foregroundPID))
                }
            }
        }

        let asked = panes.compactMap { pane in pane.pid.map { (pane: pane.surface.id, pid: $0) } }
        var cache = state.agentCache
        state.scanning = true
        WorkspaceAgents.lookupQueue.async { [weak state] in
            var agents: Set<UUID> = []
            for (pane, pid) in asked where cache.agent(pane: pane, pid: pid) != nil {
                agents.insert(pane)
            }
            cache.prune(keeping: Set(asked.map(\.pane)))

            DispatchQueue.main.async {
                guard let state else { return }
                state.scanning = false
                // Attention marks no longer ask for a save, so an agent that started,
                // stopped or changed conversation asks for one here.
                if cache.agents != state.agentCache.agents { state.setNeedsSave() }
                state.agentCache = cache

                var detected: [WorkspaceContext.ID: URL] = [:]
                var agentPanes: [WorkspaceState.AgentPane] = []
                for pane in panes {
                    if agents.contains(pane.surface.id) {
                        agentPanes.append(.init(
                            context: pane.context, tab: pane.tab, pane: pane.surface.id,
                            text: pane.surface.cachedVisibleContents.get()))
                    } else if pane.isWeb,
                              let url = WorkbenchURL.devServer(in: pane.surface.cachedVisibleContents.get()) {
                        detected[pane.context] = url
                    }
                }
                state.noteDevServers(scanned: scanned, detected: detected)
                state.noteAgentPanes(agentPanes)
            }
        }
    }

    /// Runs the scan every two seconds while the app is in front and every ten while it
    /// is not. Coming back to the front scans at once.
    private func scheduleWorkspaceScan(in state: WorkspaceState) {
        let interval = WorkspaceAgentCache.scanInterval(appActive: NSApp.isActive)
        guard state.runningTimer?.timeInterval != interval else { return }
        state.runningTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.scanWorkspaceTerminals()
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        state.runningTimer = timer
        if NSApp.isActive { scanWorkspaceTerminals() }
    }

    /// The window's first split tree as a context's first tab.
    private func firstWorkspaceTabs() -> WorkspaceTabList<WorkspaceState.TerminalTab> {
        var tabs = WorkspaceTabList<WorkspaceState.TerminalTab>()
        if !surfaceTree.isEmpty {
            tabs.insert(.init(tree: surfaceTree, focused: focusedSurface))
        }
        return tabs
    }

    /// Rebuilds a context's saved tabs, starting a shell for each pane in its saved folder.
    /// Nil when nothing was saved or nothing could be read.
    private func restoredWorkspaceTabs(
        for id: WorkspaceContext.ID,
        in state: WorkspaceState
    ) -> WorkspaceTabList<WorkspaceState.TerminalTab>? {
        guard let saved = state.takePendingTabs(for: id) else { return nil }
        var tabs = WorkspaceTabList<WorkspaceState.TerminalTab>()
        var selected: UUID?
        // A pane that was running Claude Code or Codex reopens that conversation.
        let decoder = JSONDecoder()
        decoder.userInfo[.workspaceInitialInput] = saved.initialInput
        for (index, data) in saved.trees.enumerated() {
            guard let tree = try? decoder.decode(SplitTree<Ghostty.SurfaceView>.self, from: data),
                  !tree.isEmpty else { continue }
            let tabID = tabs.insert(.init(tree: tree, focused: nil))
            if index == saved.selected { selected = tabID }
        }
        guard !tabs.isEmpty else { return nil }
        if let selected { tabs.select(selected) }
        return tabs
    }

    /// Removes the selected tab of the active context and shows the next one. Closing a
    /// workspace's last tab closes the workspace, as it would a window: it leaves the rail
    /// and the workspace next to it comes on screen. When it was the only workspace, the
    /// window stays open on its empty state.
    @discardableResult
    private func removeActiveWorkspaceTab() -> Bool {
        let state = workspace
        guard let current = state.activeContextID else { return false }

        if let selected = state.terminals[current]?.selectedID {
            state.terminals[current]?.remove(selected)
        }

        if let tab = state.terminals[current]?.selected?.item {
            DispatchQueue.main.async { [weak self] in self?.show(tab) }
            return true
        }

        let next = WorkspaceStore.neighbor(of: current, in: WorkspaceStore.shared.contexts.map(\.id))
        state.terminals[current] = nil
        closeWorkspaceIfUnused(current)

        DispatchQueue.main.async { [weak self] in
            if let next {
                self?.switchWorkspaceContext(to: next)
            } else {
                self?.showEmptyWorkspace()
            }
        }
        return true
    }

    /// A tab whose shell exited while hidden leaves its tree. A workspace left without
    /// tabs closes.
    private func workspaceSurfaceDidClose(_ surface: Ghostty.SurfaceView) {
        guard !surfaceTree.contains(surface), let state = workspaceIfLoaded,
              let location = state.location(of: surface) else { return }

        state.terminals[location.context]?.update(location.tab) { item in
            if let node = item.tree.root?.node(view: surface) {
                item.tree = item.tree.removing(node)
            }
        }

        guard state.terminals[location.context]?.tabs
            .first(where: { $0.id == location.tab })?.item.tree.isEmpty == true else { return }
        state.terminals[location.context]?.remove(location.tab)

        if state.terminals[location.context]?.isEmpty == true {
            state.terminals[location.context] = nil
            closeWorkspaceIfUnused(location.context)
        }
    }

    /// Takes a workspace whose last tab closed out of the rail, unless another window
    /// still has terminals for it.
    private func closeWorkspaceIfUnused(_ id: WorkspaceContext.ID) {
        let inUse = TerminalController.all.contains { $0.workspaceIfLoaded?.terminals[id]?.isEmpty == false }
        guard !inUse else { return }
        workspace.forgetWebModel(for: id)
        WorkspaceStore.shared.remove(id: id)
    }

    private func addWorkspaceTab(folder: URL?, baseConfig: Ghostty.SurfaceConfiguration?) {
        guard let ghosttyApp = ghostty.app, let context = workspace.activeContextID else { return }
        var config = baseConfig ?? Ghostty.SurfaceConfiguration()
        if config.workingDirectory == nil { config.workingDirectory = folder?.path }
        let view = Ghostty.SurfaceView(ghosttyApp, baseConfig: config)
        let tab = WorkspaceState.TerminalTab(tree: .init(view: view), focused: view)
        workspace.terminals[context, default: .init()].insert(tab)
        show(tab)
    }

    private func show(_ tab: WorkspaceState.TerminalTab) {
        surfaceTree = tab.tree
        if let focus = tab.representative {
            DispatchQueue.main.async { Ghostty.moveFocus(to: focus) }
        }
    }

    // MARK: Window chrome

    /// Workspace windows draw their own titlebar row: the rail runs to the top under the
    /// window buttons and the tab strip sits level with them.
    static let workspaceOwnsTitlebar = true

    func applyWorkspaceChrome() {
        guard let window, window.styleMask.contains(.titled) else { return }
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        // The toolbar below turns the whole titlebar row into a window drag, so a drag
        // on a tab or the divider moved the window. Only `WindowDragArea` moves it now.
        window.isMovable = false

        // An empty toolbar makes the system lay the titlebar out as it does for apps with
        // a sidebar: a taller row with the window buttons set in from the corner, where
        // the sidebar's panel can sit around them.
        if window.toolbar == nil {
            let toolbar = NSToolbar(identifier: "workspace")
            toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar
        }
        // The compact style keeps the row dense; the full one costs 14 more points.
        window.toolbarStyle = .unifiedCompact

        updateWorkspaceTitlebarHeight()
        // The titlebar settles a moment after the toolbar is attached.
        DispatchQueue.main.async { [weak self] in self?.updateWorkspaceTitlebarHeight() }
    }

    private func updateWorkspaceTitlebarHeight() {
        guard let window else { return }
        let height = max(window.frame.height - window.contentLayoutRect.height, 28)
        if workspace.titlebarHeight != height { workspace.titlebarHeight = height }
    }

    // MARK: Menu actions

    @objc func toggleWorkspaceRail(_ sender: Any?) {
        workspace.toggleRail()
    }

    @objc func toggleWorkspaceWorkbench(_ sender: Any?) {
        workspace.workbenchVisible.toggle()
    }

    /// Builds and runs the active Xcode workspace on its simulator.
    @objc func runWorkspaceBuild(_ sender: Any?) {
        guard let id = workspace.activeContextID,
              WorkspaceStore.shared.context(id: id)?.hasXcode == true else { return }
        workspace.selectSimulatorTab(for: id)
        workspace.simulatorModel(for: id).run()
    }

    @objc func stopWorkspaceBuild(_ sender: Any?) {
        guard let id = workspace.activeContextID,
              WorkspaceStore.shared.context(id: id)?.hasXcode == true else { return }
        workspace.simulatorModel(for: id).build.stop()
    }

    /// Adds a browser tab to the active workspace's workbench, showing the workbench.
    @objc func newWorkbenchBrowserTab(_ sender: Any?) {
        guard let id = workspace.activeContextID else { return }
        workspace.addBrowserTab(for: id)
    }

    @objc func selectNextWorkbenchTab(_ sender: Any?) {
        guard let id = workspace.activeContextID else { return }
        workspace.selectNeighborWorkbenchTab(offset: 1, for: id)
    }

    @objc func selectPreviousWorkbenchTab(_ sender: Any?) {
        guard let id = workspace.activeContextID else { return }
        workspace.selectNeighborWorkbenchTab(offset: -1, for: id)
    }

    /// What Command-R does in a workspace: reload the browser tab on screen, else run the app.
    private enum RunOrReload { case run, reload(UUID), none }

    private func runOrReload(for id: WorkspaceContext.ID?) -> RunOrReload {
        guard let id else { return .none }
        let tabs = workspace.workbenchTabs(for: id)
        if let selected = tabs.selected, selected.tab.isBrowser { return .reload(selected.id) }
        return tabs.hasSimulator ? .run : .none
    }

    /// Command-R: reloads the browser tab on screen, or runs the app when the simulator tab is.
    @objc func runOrReloadWorkbench(_ sender: Any?) {
        guard let id = workspace.activeContextID else { return }
        switch runOrReload(for: id) {
        case .run:
            runWorkspaceBuild(sender)
        case .reload(let tab):
            workspace.selectWorkbenchTab(tab, for: id)
            workspace.webModel(for: id, tab: tab).reload()
        case .none:
            break
        }
    }

    /// Command-B: builds the active Xcode workspace without installing or launching.
    @objc func buildWorkspace(_ sender: Any?) {
        guard let id = workspace.activeContextID,
              WorkspaceStore.shared.context(id: id)?.hasXcode == true else { return }
        workspace.selectSimulatorTab(for: id)
        workspace.simulatorModel(for: id).buildOnly()
    }

    /// Enables the workbench commands the active workspace supports, and names
    /// Command-R after what it does there. Nil for items that aren't the workspace's.
    func validateWorkspaceMenuItem(_ item: NSMenuItem) -> Bool? {
        let id = workspace.activeContextID
        let hasXcode = id.flatMap { WorkspaceStore.shared.context(id: $0)?.hasXcode } ?? false
        switch item.action {
        case #selector(runOrReloadWorkbench(_:)):
            let action = runOrReload(for: id)
            if case .reload = action { item.title = "Reload Page" } else { item.title = "Run App" }
            if case .none = action { return false }
            return true
        case #selector(runWorkspaceBuild(_:)), #selector(buildWorkspace(_:)), #selector(stopWorkspaceBuild(_:)):
            return hasXcode
        case #selector(newWorkbenchBrowserTab(_:)), #selector(selectNextWorkbenchTab(_:)),
             #selector(selectPreviousWorkbenchTab(_:)):
            return id != nil
        default:
            return nil
        }
    }

    @objc func newWorkspaceContext(_ sender: Any?) {
        newWorkspaceContext()
    }

    /// Menu items for Control-1 to 9 carry the position in their tag.
    @objc func selectWorkspaceContext(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        selectWorkspaceContext(position: item.tag)
    }
}
