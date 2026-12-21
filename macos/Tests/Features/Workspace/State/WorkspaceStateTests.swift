import Foundation
import Testing
@testable import Ghostty

struct WorkspaceStateTests {
    @Test func deactivatingLeavesNothingOnScreenOrSelected() {
        let state = WorkspaceState()
        let id = UUID()
        state.activate(id)
        state.deactivate()
        #expect(state.activeContextID == nil)
        #expect(state.selectedContextID == nil)
    }

    @Test func keepsWidthWithinRange() {
        #expect(WorkspaceState.clampedWorkbenchWidth(500, available: 1200) == 500)
    }

    @Test func neverNarrowerThanMinimum() {
        #expect(WorkspaceState.clampedWorkbenchWidth(100, available: 1200) == WorkspaceState.minWorkbenchWidth)
    }

    @Test func leavesRoomForTerminal() {
        #expect(WorkspaceState.clampedWorkbenchWidth(1100, available: 1200) == 1200 - WorkspaceState.minTerminalWidth)
    }

    @Test func minimumWinsInTinyWindows() {
        #expect(WorkspaceState.clampedWorkbenchWidth(400, available: 300) == WorkspaceState.minWorkbenchWidth)
    }

    @Test func defaultsShowRailAndHideWorkbench() {
        let state = WorkspaceState()
        #expect(state.railVisible)
        #expect(!state.workbenchVisible)
    }

    @Test func restoreAppliesPanelsAndKeepsUnopenedTabsForTheNextSave() {
        let a = UUID(), b = UUID(), gone = UUID()
        let saved = WorkspaceSnapshot(
            activeContext: a,
            railVisible: false,
            workbenchWidth: 512,
            workbenchShown: [a: true, b: false],
            tabs: [
                .init(context: a, trees: [Data("one".utf8), Data("two".utf8)], selected: 1),
                .init(context: b, trees: [Data("three".utf8)], selected: 0),
            ])

        let state = WorkspaceState()
        state.restore(saved)
        state.activate(a)
        #expect(!state.railVisible)
        #expect(state.workbenchWidth == 512)
        #expect(state.workbenchVisible)

        // Nothing was opened, so a save writes back what was read.
        #expect(state.snapshot(order: [a, b], encode: { _ in nil }) == saved)
        // A context that left the rail drops out.
        #expect(state.snapshot(order: [b, gone], encode: { _ in nil }).tabs.map(\.context) == [b])

        // Saved tabs are handed over once.
        #expect(state.takePendingTabs(for: a)?.selected == 1)
        #expect(state.takePendingTabs(for: a) == nil)
    }

    @Test func snapshotSavesOpenTabsWithTheSelectedPosition() {
        let a = UUID()
        let state = WorkspaceState()
        state.activate(a)
        var tabs = WorkspaceTabList<WorkspaceState.TerminalTab>()
        let first = tabs.insert(.init(tree: .init(), focused: nil))
        tabs.insert(.init(tree: .init(), focused: nil))
        tabs.insert(.init(tree: .init(), focused: nil))
        tabs.select(first)
        tabs.selectNeighbor(offset: 1)
        state.terminals[a] = tabs

        var count = 0
        let snapshot = state.snapshot(order: [a]) { _ in
            count += 1
            // The first tab can't be saved; the selection still lands on the right one.
            return count == 1 ? nil : Data("tab \(count)".utf8)
        }
        #expect(snapshot.tabs == [.init(context: a, trees: [Data("tab 2".utf8), Data("tab 3".utf8)], selected: 0)])
        #expect(snapshot.activeContext == a)
    }
}
