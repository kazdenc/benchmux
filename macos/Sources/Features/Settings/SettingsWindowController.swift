import AppKit
import SwiftUI

/// The settings window: toolbar tabs like the system's own apps, one window app-wide.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let contentWidth: CGFloat = 560
    private static var shared: SettingsWindowController?

    /// Shows the window, creating it on first use.
    static func show(ghostty: Ghostty.App) {
        let controller = shared ?? SettingsWindowController(ghostty: ghostty)
        shared = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(ghostty: Ghostty.App) {
        let model = SettingsModel(ghostty: ghostty)
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(Self.tab(
            "General", symbol: "gearshape", view: GeneralSettingsView(model: model)))
        tabs.addTabViewItem(Self.tab(
            "Appearance", symbol: "paintpalette", view: AppearanceSettingsView(model: model)))
        tabs.addTabViewItem(Self.tab(
            "Text", symbol: "textformat", view: TextSettingsView(model: model)))
        tabs.addTabViewItem(Self.tab(
            "Shortcuts", symbol: "keyboard", view: ShortcutsSettingsView(model: model)))
        tabs.selectedTabViewItemIndex = 1

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("BenchSettings")
        super.init(window: window)
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func tab<V: View>(_ label: String, symbol: String, view: V) -> NSTabViewItem {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        // The tab controller titles the window after the selected tab's view controller.
        host.title = label
        let item = NSTabViewItem(viewController: host)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }
}
