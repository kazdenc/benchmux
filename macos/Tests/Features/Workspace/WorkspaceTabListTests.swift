import Foundation
import Testing
@testable import Ghostty

struct WorkspaceTabListTests {
    private func list(_ items: [String]) -> WorkspaceTabList<String> {
        var list = WorkspaceTabList<String>()
        for item in items { list.insert(item) }
        return list
    }

    private func items(_ list: WorkspaceTabList<String>) -> [String] {
        list.tabs.map(\.item)
    }

    @Test func insertGoesAfterSelectedAndSelects() {
        var tabs = list(["a", "b", "c"])
        tabs.select(position: 1)
        tabs.insert("new")
        #expect(items(tabs) == ["a", "new", "b", "c"])
        #expect(tabs.selected?.item == "new")
    }

    @Test func moveKeepsTheSelection() {
        var tabs = list(["a", "b", "c"])
        tabs.select(position: 1)
        tabs.move(tabs.tabs[0].id, to: 2)
        #expect(items(tabs) == ["b", "c", "a"])
        #expect(tabs.selected?.item == "a")
        tabs.move(tabs.tabs[2].id, to: 0)
        #expect(items(tabs) == ["a", "b", "c"])
        tabs.move(UUID(), to: 1)
        #expect(items(tabs) == ["a", "b", "c"])
    }

    @Test func draggedTabLandsPastTheMiddlesItCrossed() {
        let mids: [CGFloat] = [50, 150, 250]
        // Not yet past the next tab's middle.
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 0, translation: 90) == 0)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 0, translation: 110) == 1)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 0, translation: 900) == 2)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 2, translation: -210) == 0)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 2, translation: -60) == 2)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 2, translation: -110) == 1)
        #expect(WorkspaceTabList<String>.dropIndex(midXs: mids, source: 5, translation: 10) == 5)
    }

    @Test func othersStepAsideForTheDraggedItem() {
        // Dragging the first of four to the third: the second and third step back.
        #expect((0..<4).map { WorkspaceTabList<String>.shift(of: $0, source: 0, target: 2) } == [0, -1, -1, 0])
        // Dragging the last to the second: the second and third step forward.
        #expect((0..<4).map { WorkspaceTabList<String>.shift(of: $0, source: 3, target: 1) } == [0, 1, 1, 0])
        #expect((0..<3).map { WorkspaceTabList<String>.shift(of: $0, source: 1, target: 1) } == [0, 0, 0])
    }

    @Test func webLinksOpenInThePreview() {
        #expect(WorkbenchURL.opensInPreview(URL(string: "http://localhost:5760/")!))
        #expect(WorkbenchURL.opensInPreview(URL(string: "https://example.com/docs")!))
        #expect(!WorkbenchURL.opensInPreview(URL(string: "mailto:a@example.com")!))
        #expect(!WorkbenchURL.opensInPreview(URL(fileURLWithPath: "/tmp/index.html")))
        #expect(!WorkbenchURL.opensInPreview(URL(string: "https:relative")!))
    }

    @Test func insertIntoEmptyListSelects() {
        var tabs = WorkspaceTabList<String>()
        tabs.insert("a")
        #expect(tabs.selected?.item == "a")
    }

    @Test func positionPastEndSelectsLast() {
        var tabs = list(["a", "b", "c"])
        tabs.select(position: 1)
        tabs.select(position: 9)
        #expect(tabs.selected?.item == "c")
    }

    @Test func positionZeroIsIgnored() {
        var tabs = list(["a", "b"])
        tabs.select(position: 0)
        #expect(tabs.selected?.item == "b")
    }

    @Test func neighborWrapsBothWays() {
        var tabs = list(["a", "b", "c"])
        tabs.selectNeighbor(offset: 1)
        #expect(tabs.selected?.item == "a")
        tabs.selectNeighbor(offset: -1)
        #expect(tabs.selected?.item == "c")
    }

    @Test func removingSelectedPicksRightNeighbor() {
        var tabs = list(["a", "b", "c"])
        tabs.select(position: 2)
        tabs.remove(tabs.selectedID!)
        #expect(tabs.selected?.item == "c")
    }

    @Test func removingLastSelectedPicksLeftNeighbor() {
        var tabs = list(["a", "b", "c"])
        tabs.remove(tabs.selectedID!)
        #expect(tabs.selected?.item == "b")
    }

    @Test func removingUnselectedKeepsSelection() {
        var tabs = list(["a", "b", "c"])
        tabs.remove(tabs.tabs[0].id)
        #expect(tabs.selected?.item == "c")
        #expect(items(tabs) == ["b", "c"])
    }

    @Test func removingOnlyTabEmptiesSelection() {
        var tabs = list(["a"])
        #expect(tabs.remove(tabs.selectedID!) == "a")
        #expect(tabs.isEmpty)
        #expect(tabs.selectedID == nil)
    }

    @Test func moveStopsAtEnds() {
        var tabs = list(["a", "b", "c"])
        tabs.select(position: 2)
        tabs.moveSelected(by: 5)
        #expect(items(tabs) == ["a", "c", "b"])
        tabs.moveSelected(by: -5)
        #expect(items(tabs) == ["b", "a", "c"])
        #expect(tabs.selected?.item == "b")
    }

    @Test func updateChangesOnlyThatTab() {
        var tabs = list(["a", "b"])
        tabs.update(tabs.tabs[0].id) { $0 = "z" }
        #expect(items(tabs) == ["z", "b"])
    }

    @Test func selectUnknownIDIsIgnored() {
        var tabs = list(["a", "b"])
        tabs.select(UUID())
        #expect(tabs.selected?.item == "b")
    }
}
