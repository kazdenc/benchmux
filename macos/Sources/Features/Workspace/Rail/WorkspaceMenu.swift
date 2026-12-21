import AppKit

/// Adds the workspace items to the View menu at launch, so `MainMenu.xib` stays as upstream ships it.
enum WorkspaceMenu {
    /// Positions that get a Control-number shortcut.
    static let shortcutCount = 9

    private static let contextsDelegate = ContextsMenuDelegate()

    static func install() {
        guard let viewMenu = NSApp.mainMenu?.item(withTitle: "View")?.submenu else { return }

        // Command-R, -B and -. act on the workbench as in Xcode and a browser. Control-Command-R
        // and -. were the first shortcuts for Run and Stop and stay as alternates. Workbench
        // tabs use Control-Command; Shift-bracket mirrors a browser's next and previous tab,
        // since plain Control-Command-bracket moves between splits.
        let items: [NSMenuItem] = [
            item("New Project", #selector(TerminalController.newWorkspaceContext(_:)), "n"),
            item("Toggle Sidebar", #selector(TerminalController.toggleWorkspaceRail(_:)), "s"),
            item("Toggle Workbench", #selector(TerminalController.toggleWorkspaceWorkbench(_:)), "b"),
            item("Run App", #selector(TerminalController.runOrReloadWorkbench(_:)), "r", [.command]),
            alternate(item("Run App", #selector(TerminalController.runWorkspaceBuild(_:)), "r")),
            item("Build", #selector(TerminalController.buildWorkspace(_:)), "b", [.command]),
            item("Stop", #selector(TerminalController.stopWorkspaceBuild(_:)), ".", [.command]),
            alternate(item("Stop", #selector(TerminalController.stopWorkspaceBuild(_:)), ".")),
            item("New Browser Tab", #selector(TerminalController.newWorkbenchBrowserTab(_:)), "t"),
            item("Next Workbench Tab", #selector(TerminalController.selectNextWorkbenchTab(_:)), "}"),
            item("Previous Workbench Tab", #selector(TerminalController.selectPreviousWorkbenchTab(_:)), "{"),
        ]

        for (index, item) in items.enumerated() {
            viewMenu.insertItem(item, at: index)
        }

        let goTo = NSMenuItem(title: "Go to Project", action: nil, keyEquivalent: "")
        goTo.submenu = contextsMenu()
        viewMenu.insertItem(goTo, at: items.count)
        viewMenu.insertItem(.separator(), at: items.count + 1)
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String,
        _ modifiers: NSEvent.ModifierFlags = [.control, .command]
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    /// Shown in place of the item above it while Control is held; its shortcut works either way.
    private static func alternate(_ item: NSMenuItem) -> NSMenuItem {
        item.isAlternate = true
        return item
    }

    /// Control-1 to 9 select contexts by their place in the rail. The items exist up front
    /// so the shortcuts work before the menu is ever opened; titles follow the rail.
    private static func contextsMenu() -> NSMenu {
        let menu = NSMenu(title: "Go to Project")
        menu.delegate = contextsDelegate
        for position in 1...shortcutCount {
            let item = NSMenuItem(
                title: "Project \(position)",
                action: #selector(TerminalController.selectWorkspaceContext(_:)),
                keyEquivalent: "\(position)")
            item.keyEquivalentModifierMask = [.control]
            item.tag = position
            menu.addItem(item)
        }
        return menu
    }

    private final class ContextsMenuDelegate: NSObject, NSMenuDelegate {
        func menuNeedsUpdate(_ menu: NSMenu) {
            let contexts = WorkspaceStore.shared.contexts
            for item in menu.items {
                let index = item.tag - 1
                item.title = contexts.indices.contains(index)
                    ? WorkspaceStore.shared.displayName(of: contexts[index])
                    : "Project \(item.tag)"
            }
        }
    }
}
