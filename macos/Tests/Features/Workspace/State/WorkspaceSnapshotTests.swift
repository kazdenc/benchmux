import Foundation
import Testing
@testable import Ghostty

struct WorkspaceSnapshotTests {
    private let a = UUID(), b = UUID(), gone = UUID()

    private func tabs(_ context: UUID, _ count: Int = 1) -> WorkspaceSnapshot.Tabs {
        .init(context: context, trees: (0..<count).map { Data("tree \($0)".utf8) }, selected: 0)
    }

    @Test func pruneDropsWorkspacesThatNoLongerExist() {
        let snapshot = WorkspaceSnapshot(
            activeContext: a,
            workbenchShown: [a: true, gone: false],
            tabs: [tabs(gone), tabs(a, 2), tabs(b)])
        let pruned = snapshot.pruned(to: [a, b])
        #expect(pruned.tabs.map(\.context) == [a, b])
        #expect(pruned.workbenchShown == [a: true])
        #expect(pruned.activeContext == a)
    }

    @Test func activeFallsBackToTheFirstWorkspaceWithTabs() {
        let snapshot = WorkspaceSnapshot(activeContext: gone, tabs: [tabs(gone), tabs(b)])
        #expect(snapshot.pruned(to: [a, b]).activeContext == b)
        #expect(snapshot.pruned(to: []).activeContext == nil)
    }

    @Test func pruneDropsEmptyAndRepeatedEntries() {
        let snapshot = WorkspaceSnapshot(activeContext: a, tabs: [tabs(a, 0), tabs(b), tabs(b, 3)])
        let pruned = snapshot.pruned(to: [a, b])
        #expect(pruned.tabs == [tabs(b)])
        // The active workspace exists, so it stays active and opens with a new tab.
        #expect(pruned.activeContext == a)
    }

    @Test func fileRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-tests-\(UUID().uuidString)/window.json")
        let snapshot = WorkspaceSnapshot(
            activeContext: b,
            railVisible: false,
            workbenchWidth: 388,
            workbenchShown: [a: false],
            tabs: [tabs(a, 2), tabs(b)])
        try snapshot.save(to: url)
        #expect(WorkspaceSnapshot.load(from: url) == snapshot)
    }

    @Test func workbenchTabsRoundTripAndPrune() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-tests-\(UUID().uuidString)/window.json")
        var atlas = WorkbenchTabs(sides: [.simulator, .browser], previewURL: URL(string: "http://localhost:5173/"))
        atlas.addBrowser(URL(string: "https://docs.example.com/"))
        let snapshot = WorkspaceSnapshot(
            activeContext: a,
            workbenchTabs: [a: atlas, b: WorkbenchTabs(sides: [.browser])],
            tabs: [tabs(a)])
        try snapshot.save(to: url)
        let loaded = try #require(WorkspaceSnapshot.load(from: url))
        #expect(loaded.workbenchTabs == snapshot.workbenchTabs)
        #expect(loaded.workbenchTabs[a]?.selected?.tab == .browser(URL(string: "https://docs.example.com/")))
        #expect(snapshot.pruned(to: [a]).workbenchTabs.keys.sorted { $0.uuidString < $1.uuidString } == [a])
    }

    /// A tab kind from a newer build is skipped, and the rest of the window still loads.
    @Test func unreadableWorkbenchTabsAreSkipped() throws {
        let tab = UUID(), future = UUID()
        let json = """
        {"activeContext":"\(a.uuidString)","workbenchTabs":[
          "\(a.uuidString)",{"entries":[{"id":"\(future.uuidString)","kind":"terminal"},{"id":"\(tab.uuidString)","kind":"browser","url":"http://localhost:3000/"}],"selected":"\(future.uuidString)"},
          "\(b.uuidString)","not tabs"
        ]}
        """
        let snapshot = try JSONDecoder().decode(WorkspaceSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.activeContext == a)
        #expect(snapshot.workbenchTabs[a]?.entries.map(\.id) == [tab])
        // The selected tab was the one skipped, so the first tab left is selected.
        #expect(snapshot.workbenchTabs[a]?.selectedID == tab)
        #expect(snapshot.workbenchTabs[b] == nil)
    }

    @Test func missingOrCorruptFileIsNoSnapshot() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-tests-\(UUID().uuidString)")
        let url = folder.appendingPathComponent("window.json")
        #expect(WorkspaceSnapshot.load(from: url) == nil)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(WorkspaceSnapshot.load(from: url) == nil)
    }
}
