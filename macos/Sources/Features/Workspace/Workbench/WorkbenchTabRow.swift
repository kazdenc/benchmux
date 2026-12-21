import SwiftUI

/// The workbench's tabs, in the titlebar row: the simulator for an Xcode project, then
/// browser pages, then a button for a new page. Tabs share the terminal tab strip's capsules.
struct WorkbenchTabRow: View {
    @ObservedObject var workspace: WorkspaceState
    let id: WorkspaceContext.ID
    let tabs: WorkbenchTabs

    var body: some View {
        let height = PillMetrics.height(titlebar: workspace.titlebarHeight)
        HStack(spacing: 4) {
            ForEach(tabs.entries) { entry in
                let select = { workspace.selectWorkbenchTab(entry.id, for: id) }
                let isSelected = entry.id == tabs.selectedID
                switch entry.tab {
                case .simulator:
                    SimulatorTabItem(model: workspace.simulatorModel(for: id), isSelected: isSelected, height: height, select: select)
                case .browser:
                    BrowserTabItem(
                        model: workspace.webModel(for: id, tab: entry.id),
                        isSelected: isSelected,
                        height: height,
                        select: select,
                        close: tabs.canClose(entry.id) ? { workspace.closeWorkbenchTab(entry.id, for: id) } : nil)
                }
            }

            Button {
                workspace.addBrowserTab(for: id)
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(PillIconButtonStyle(size: height))
            .fixedSize()
            .layoutPriority(1)
            .help("New browser tab (⌃⌘T)")
            .accessibilityLabel("New browser tab")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: workspace.titlebarHeight)
        .background(WindowDragArea())
    }

    /// The page title, else the host and port, else "New tab".
    static func browserTitle(pageTitle: String, url: URL?) -> String {
        let trimmed = pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        guard let url, let host = url.host() else { return "New tab" }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}

private struct SimulatorTabItem: View {
    @ObservedObject var model: WorkbenchSimulatorModel
    let isSelected: Bool
    let height: CGFloat
    let select: () -> Void

    var body: some View {
        WorkbenchTabItem(
            title: model.device?.name ?? "Simulator",
            symbol: model.device?.isMac == true ? "desktopcomputer" : "iphone",
            isSelected: isSelected,
            height: height,
            select: select,
            close: nil)
    }
}

private struct BrowserTabItem: View {
    @ObservedObject var model: WorkbenchWebModel
    let isSelected: Bool
    let height: CGFloat
    let select: () -> Void
    let close: (() -> Void)?

    var body: some View {
        WorkbenchTabItem(
            title: WorkbenchTabRow.browserTitle(pageTitle: model.title, url: model.currentURL),
            symbol: "globe",
            isSelected: isSelected,
            height: height,
            select: select,
            close: close)
    }
}

/// One tab: an icon and a title, with a close button at the far right on hover when the
/// tab can close.
private struct WorkbenchTabItem: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let height: CGFloat
    let select: () -> Void
    let close: (() -> Void)?

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .frame(width: 16, height: 16)

            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)

            // The slot is held while hidden so the tab keeps its width on hover.
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                }
                .buttonStyle(PillIconButtonStyle(size: 16))
                .opacity(hovering ? 1 : 0)
                .help("Close tab")
                .accessibilityLabel("Close tab")
            }
        }
        .font(.callout)
        .foregroundStyle(isSelected ? .primary : .secondary)
        .padding(.horizontal, 8)
        // At the 375-point minimum, titles shorten down to the icon before `+` is pushed out.
        .frame(minWidth: 32, maxWidth: 180, minHeight: height, maxHeight: height)
        .background(
            Capsule()
                .fill(isSelected ? Color.primary.opacity(PillMetrics.selected)
                    : hovering ? Color.primary.opacity(PillMetrics.hover) : .clear))
        .contentShape(Capsule())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
