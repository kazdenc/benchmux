import Foundation
import Testing
@testable import Ghostty

/// A scratch directory tree for one test.
private struct Scratch {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("workspace-tests-\(UUID().uuidString)", isDirectory: true)

    /// Creates `path` under the scratch root, plus any files or folders inside it.
    @discardableResult
    func folder(_ path: String, containing names: [String] = []) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for name in names {
            let item = url.appendingPathComponent(name)
            if name == ".git" || name.hasSuffix(".xcodeproj") || name.hasSuffix(".xcworkspace") {
                try FileManager.default.createDirectory(at: item, withIntermediateDirectories: true)
            } else {
                try Data("{}".utf8).write(to: item)
            }
        }
        return url.standardizedFileURL
    }

    var storeFile: URL { root.appendingPathComponent("store/workspace.json") }

    func store() -> WorkspaceStore {
        WorkspaceStore(fileURL: storeFile, homeFolder: root.appendingPathComponent("home"))
    }
}

struct WorkspaceContextTests {
    @Test func packageJSONIsWeb() throws {
        let url = try Scratch().folder("app", containing: ["package.json"])
        #expect(WorkspaceContext.detectKind(in: url) == .web)
    }

    @Test func xcodeProjectIsXcode() throws {
        let url = try Scratch().folder("app", containing: ["MyApp.xcodeproj"])
        #expect(WorkspaceContext.detectKind(in: url) == .xcode)
    }

    @Test func xcodeWorkspaceIsXcode() throws {
        let url = try Scratch().folder("app", containing: ["MyApp.xcworkspace"])
        #expect(WorkspaceContext.detectKind(in: url) == .xcode)
    }

    @Test func xcodeWinsOverPackageJSON() throws {
        let url = try Scratch().folder("app", containing: ["package.json", "MyApp.xcodeproj"])
        #expect(WorkspaceContext.detectKind(in: url) == .xcode)
    }

    @Test func xcodeProjectOneFolderDownIsFound() throws {
        let scratch = Scratch()
        let url = try scratch.folder("atlas", containing: ["package.json"])
        try scratch.folder("atlas/docs")
        try scratch.folder("atlas/ios", containing: ["Atlas.xcodeproj"])
        #expect(SimulatorDevices.xcodeDocument(in: url)?.path.hasSuffix("atlas/ios/Atlas.xcodeproj") == true)
        #expect(SimulatorDevices.projectNames(in: url) == ["atlas", "Atlas"])
        #expect(WorkspaceContext.detect(in: url) == .init(hasXcode: true, hasWeb: true))
        #expect(WorkspaceContext.detectKind(in: url) == .xcode)
    }

    @Test func appFoldersComeBeforeOthersAndTheTopComesFirst() throws {
        let scratch = Scratch()
        let url = try scratch.folder("app")
        try scratch.folder("app/Examples", containing: ["Demo.xcodeproj"])
        try scratch.folder("app/macos", containing: ["Mac.xcodeproj"])
        #expect(SimulatorDevices.xcodeDocument(in: url)?.lastPathComponent == "Mac.xcodeproj")
        try scratch.folder("app", containing: ["Top.xcodeproj"])
        #expect(SimulatorDevices.xcodeDocument(in: url)?.lastPathComponent == "Top.xcodeproj")
    }

    @Test func xcodeProjectsInDependenciesOrTwoFoldersDownAreIgnored() throws {
        let scratch = Scratch()
        let url = try scratch.folder("app", containing: ["package.json"])
        try scratch.folder("app/node_modules", containing: ["Dep.xcodeproj"])
        try scratch.folder("app/packages/native", containing: ["Deep.xcodeproj"])
        #expect(SimulatorDevices.xcodeDocument(in: url) == nil)
        #expect(WorkspaceContext.detect(in: url) == .init(hasXcode: false, hasWeb: true))
    }

    @Test func aSavedContextIsDetectedAgainAtLaunch() throws {
        let scratch = Scratch()
        let url = try scratch.folder("atlas", containing: ["package.json"])
        try scratch.folder("atlas/ios", containing: ["Atlas.xcodeproj"])
        try scratch.folder("store")
        let saved = """
        {"contexts":[
          {"folder":"\(url.absoluteString)","id":"11111111-1111-1111-1111-111111111111","kind":"web"},
          {"folder":"file:///Volumes/Unplugged/app/","id":"22222222-2222-2222-2222-222222222222","kind":"xcode"}
        ],"version":2}
        """
        try Data(saved.utf8).write(to: scratch.storeFile)

        let store = scratch.store()
        #expect(store.contexts.map(\.kind) == [.xcode, .xcode])
        #expect(store.contexts.map(\.hasXcode) == [true, true])
        #expect(store.contexts.map(\.hasWeb) == [true, false])
        // The new facts reach the file, and the kind an older build reads follows them.
        #expect(scratch.store().contexts == store.contexts)
        #expect(try String(contentsOf: scratch.storeFile, encoding: .utf8).contains(#""hasWeb" : true"#))
    }

    @Test func workbenchTabsFollowWhatTheProjectHas() {
        func sides(xcode: Bool, web: Bool) -> [WorkbenchSide] {
            var context = WorkspaceContext()
            context.hasXcode = xcode
            context.hasWeb = web
            return context.workbenchSides
        }
        #expect(sides(xcode: true, web: true) == [.simulator, .browser])
        #expect(sides(xcode: true, web: false) == [.simulator])
        #expect(sides(xcode: false, web: true) == [.browser])
        #expect(sides(xcode: false, web: false) == [.browser])
    }

    @Test func browserTabIsNamedAfterThePageThenTheHost() {
        let url = URL(string: "http://localhost:5173/settings")
        #expect(WorkbenchTabRow.browserTitle(pageTitle: "Atlas", url: url) == "Atlas")
        #expect(WorkbenchTabRow.browserTitle(pageTitle: "  ", url: url) == "localhost:5173")
        #expect(WorkbenchTabRow.browserTitle(pageTitle: "", url: URL(string: "https://example.com/a")) == "example.com")
        #expect(WorkbenchTabRow.browserTitle(pageTitle: "", url: nil) == "New tab")
    }

    @Test func emptyFolderIsOther() throws {
        #expect(WorkspaceContext.detectKind(in: try Scratch().folder("app")) == .other)
    }

    @Test func projectRootIsNearestGitFolder() throws {
        let scratch = Scratch()
        let repo = try scratch.folder("repo", containing: [".git"])
        let deep = try scratch.folder("repo/src/views")
        #expect(WorkspaceContext.projectRoot(for: deep) == repo)
        #expect(WorkspaceContext.projectRoot(for: repo) == repo)
    }

    @Test func noRepoReturnsNil() throws {
        #expect(WorkspaceContext.projectRoot(for: try Scratch().folder("plain/deep")) == nil)
        #expect(WorkspaceContext.projectRoot(for: URL(fileURLWithPath: "/")) == nil)
    }

    @Test func gitFileCountsAsRoot() throws {
        // Worktrees and submodules use a .git file instead of a folder.
        let scratch = Scratch()
        let repo = try scratch.folder("worktree")
        try Data("gitdir: elsewhere".utf8).write(to: repo.appendingPathComponent(".git"))
        #expect(WorkspaceContext.projectRoot(for: repo) == repo)
    }

    @Test func nameFollowsFolderUntilRenamed() {
        var context = WorkspaceContext(folder: URL(fileURLWithPath: "/tmp/BiteTime"))
        #expect(context.name == "BiteTime")
        context.customName = "Bites"
        #expect(context.name == "Bites")
        #expect(WorkspaceContext().name == "New project")
    }
}

struct WorkspaceStoreTests {
    @Test func newContextIsEmpty() {
        let store = Scratch().store()
        let context = store.create()
        #expect(context.folder == nil)
        #expect(store.contexts == [context])
    }

    @Test func firstRunHintShowsUntilAProjectMaps() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let first = store.create()
        #expect(store.showsFirstRunHint(for: first.id))

        let second = store.create()
        let repo = try scratch.folder("my-site", containing: [".git"])
        store.noteWorkingDirectory(repo, for: second.id)
        #expect(!store.showsFirstRunHint(for: first.id))
        #expect(!store.showsFirstRunHint(for: second.id))
        #expect(!store.showsFirstRunHint(for: nil))
    }

    @Test func cdIntoRepoMapsToRepoRoot() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let repo = try scratch.folder("BiteTime", containing: [".git", "BiteTime.xcodeproj"])
        let deep = try scratch.folder("BiteTime/Sources")
        let id = store.create().id

        store.noteWorkingDirectory(deep, for: id)

        let context = try #require(store.context(id: id))
        #expect(context.folder == repo)
        #expect(context.kind == .xcode)
        #expect(context.name == "BiteTime")
    }

    @Test func cdIntoAnotherRepoRemaps() throws {
        let scratch = Scratch()
        let store = scratch.store()
        try scratch.folder("one", containing: [".git"])
        let two = try scratch.folder("two", containing: [".git", "package.json"])
        let id = store.create().id

        store.noteWorkingDirectory(try scratch.folder("one"), for: id)
        store.noteWorkingDirectory(two, for: id)

        #expect(store.context(id: id)?.folder == two)
        #expect(store.context(id: id)?.kind == .web)
    }

    @Test func plainFolderMapsOnlyWhenUnmapped() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let notes = try scratch.folder("notes")
        let id = store.create().id

        store.noteWorkingDirectory(notes, for: id)
        #expect(store.context(id: id)?.folder == notes)

        store.noteWorkingDirectory(try scratch.folder("downloads"), for: id)
        #expect(store.context(id: id)?.folder == notes)
    }

    @Test func homeFolderNeverMaps() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let id = store.create().id
        store.noteWorkingDirectory(try scratch.folder("home"), for: id)
        #expect(store.context(id: id)?.folder == nil)
    }

    @Test func renameAndClear() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let id = store.create().id
        store.noteWorkingDirectory(try scratch.folder("repo", containing: [".git"]), for: id)

        store.rename(id: id, to: "  Main app ")
        #expect(store.context(id: id)?.name == "Main app")

        store.rename(id: id, to: "")
        #expect(store.context(id: id)?.name == "repo")
    }

    @Test func onlyMappedContextsAreSaved() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let mapped = store.create().id
        store.create()
        store.noteWorkingDirectory(try scratch.folder("repo", containing: [".git"]), for: mapped)

        let reloaded = scratch.store()
        #expect(reloaded.contexts.map(\.id) == [mapped])
        #expect(reloaded.contexts.first?.name == "repo")
    }

    @Test func removePersists() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let a = store.create().id
        let b = store.create().id
        store.noteWorkingDirectory(try scratch.folder("a", containing: [".git"]), for: a)
        store.noteWorkingDirectory(try scratch.folder("b", containing: [".git"]), for: b)

        store.remove(id: a)
        #expect(scratch.store().contexts.map(\.id) == [b])
    }

    @Test func corruptFileStartsEmpty() throws {
        let scratch = Scratch()
        try FileManager.default.createDirectory(
            at: scratch.storeFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: scratch.storeFile)
        #expect(scratch.store().contexts.isEmpty)
    }

    @Test func contextsCanShareAFolderAndAreNumbered() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let repo = try scratch.folder("Fasted", containing: [".git"])
        let first = store.create().id
        let second = store.create().id
        let other = store.create().id

        #expect(store.noteWorkingDirectory(repo, for: first) == .mapped)
        #expect(store.noteWorkingDirectory(try scratch.folder("Fasted/Sources"), for: second) == .mapped)
        store.noteWorkingDirectory(try scratch.folder("Other", containing: [".git"]), for: other)
        #expect(store.contexts.map { store.displayName(of: $0) } == ["Fasted", "Fasted 2", "Other"])

        // Both survive a relaunch, and a rename takes a context out of the numbering.
        let reloaded = scratch.store()
        #expect(reloaded.contexts.map(\.id) == [first, second, other])
        reloaded.rename(id: first, to: "Fasted main")
        #expect(reloaded.contexts.map { reloaded.displayName(of: $0) } == ["Fasted main", "Fasted", "Other"])
    }

    @Test func closingAWorkspaceShowsTheOneBelowOrElseAbove() {
        let a = UUID(), b = UUID(), c = UUID()
        #expect(WorkspaceStore.neighbor(of: a, in: [a, b, c]) == b)
        #expect(WorkspaceStore.neighbor(of: b, in: [a, b, c]) == c)
        #expect(WorkspaceStore.neighbor(of: c, in: [a, b, c]) == b)
        #expect(WorkspaceStore.neighbor(of: a, in: [a]) == nil)
        // One already gone from the rail falls back to the first.
        #expect(WorkspaceStore.neighbor(of: UUID(), in: [a, b]) == a)
    }

    @Test func movePersistsTheNewOrder() throws {
        let scratch = Scratch()
        let store = scratch.store()
        var ids: [UUID] = []
        for name in ["a", "b", "c"] {
            let id = store.create().id
            store.noteWorkingDirectory(try scratch.folder(name, containing: [".git"]), for: id)
            ids.append(id)
        }

        // Dragging the first row below the last.
        store.move(fromOffsets: [0], toOffset: 3)
        #expect(store.contexts.map(\.id) == [ids[1], ids[2], ids[0]])
        // Dragging the last row to the top.
        store.move(fromOffsets: [2], toOffset: 0)
        #expect(store.contexts.map(\.id) == ids)
        store.move(fromOffsets: [1], toOffset: 0)
        #expect(scratch.store().contexts.map(\.id) == [ids[1], ids[0], ids[2]])
        // Out of range offsets change nothing.
        store.move(fromOffsets: [9], toOffset: 0)
        #expect(store.contexts.map(\.id) == [ids[1], ids[0], ids[2]])
    }

    @Test func dragDistancePicksTheRowToLandOn() {
        // Less than half a row keeps the row where it is.
        #expect(WorkspaceStore.dropIndex(from: 1, translation: 13, rowHeight: 28, count: 4) == 1)
        #expect(WorkspaceStore.dropIndex(from: 1, translation: 15, rowHeight: 28, count: 4) == 2)
        #expect(WorkspaceStore.dropIndex(from: 1, translation: -20, rowHeight: 28, count: 4) == 0)
        // Past either end stops at the first or last row.
        #expect(WorkspaceStore.dropIndex(from: 1, translation: 500, rowHeight: 28, count: 4) == 3)
        #expect(WorkspaceStore.dropIndex(from: 1, translation: -500, rowHeight: 28, count: 4) == 0)
        #expect(WorkspaceStore.dropIndex(from: 2, translation: 40, rowHeight: 0, count: 4) == 2)
    }

    // MARK: Folders

    private func threeWorkspaces(_ scratch: Scratch, _ store: WorkspaceStore) throws -> [UUID] {
        var ids: [UUID] = []
        for name in ["a", "b", "c"] {
            let id = store.create().id
            store.noteWorkingDirectory(try scratch.folder(name, containing: [".git"]), for: id)
            ids.append(id)
        }
        return ids
    }

    @Test func foldersSitBelowLooseWorkspacesAndPersist() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)

        let group = store.createGroup(containing: ids[0])
        #expect(store.contexts.map(\.id) == [ids[1], ids[2], ids[0]])
        #expect(store.rows == [
            .workspace(ids[1], grouped: false), .workspace(ids[2], grouped: false),
            .group(group.id), .workspace(ids[0], grouped: true),
        ])

        store.renameGroup(id: group.id, to: "  Apps ")
        store.renameGroup(id: group.id, to: " ")
        store.setCollapsed(true, group: group.id)
        #expect(store.rows == [.workspace(ids[1], grouped: false), .workspace(ids[2], grouped: false), .group(group.id)])

        let reloaded = scratch.store()
        #expect(reloaded.groups == [WorkspaceGroup(id: group.id, name: "Apps", collapsed: true)])
        #expect(reloaded.contexts.map(\.id) == [ids[1], ids[2], ids[0]])

        // A new workspace joins the loose ones, above the folders.
        let fresh = store.create().id
        #expect(store.contexts.map(\.id) == [ids[1], ids[2], fresh, ids[0]])
    }

    @Test func revealOpensTheFolderHoldingAWorkspace() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let group = store.createGroup(containing: ids[2])
        store.setCollapsed(true, group: group.id)
        store.reveal(ids[0])
        #expect(store.group(id: group.id)?.collapsed == true)
        store.reveal(ids[2])
        #expect(store.group(id: group.id)?.collapsed == false)
    }

    @Test func deletingAFolderKeepsItsWorkspaces() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let group = store.createGroup(containing: ids[0])
        store.setGroup(group.id, for: ids[1])
        store.removeGroup(id: group.id)
        #expect(store.groups.isEmpty)
        #expect(store.contexts.map(\.id) == [ids[2], ids[0], ids[1]])
        #expect(store.contexts.allSatisfy { $0.groupID == nil })
    }

    @Test func setGroupMovesInAndOut() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let first = store.createGroup()
        let second = store.createGroup()
        store.setGroup(second.id, for: ids[0])
        store.setGroup(first.id, for: ids[1])
        #expect(store.contexts.map(\.id) == [ids[2], ids[1], ids[0]])
        store.setGroup(nil, for: ids[1])
        #expect(store.contexts.map(\.id) == [ids[2], ids[1], ids[0]])
        #expect(store.context(id: ids[1])?.groupID == nil)
        // A folder that doesn't exist changes nothing.
        store.setGroup(UUID(), for: ids[2])
        #expect(store.context(id: ids[2])?.groupID == nil)
    }

    @Test func draggingAWorkspaceJoinsTheFolderAboveIt() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let group = store.createGroup(containing: ids[2])
        // Rows: a, b, [folder], c

        // Dropping a below the folder line puts it first in the folder.
        store.moveWorkspace(ids[0], toRow: 2)
        #expect(store.rows == [
            .workspace(ids[1], grouped: false), .group(group.id),
            .workspace(ids[0], grouped: true), .workspace(ids[2], grouped: true),
        ])

        // Dropping c above the folder line takes it out.
        store.moveWorkspace(ids[2], toRow: 1)
        #expect(store.rows == [
            .workspace(ids[1], grouped: false), .workspace(ids[2], grouped: false),
            .group(group.id), .workspace(ids[0], grouped: true),
        ])
        #expect(scratch.store().context(id: ids[2])?.groupID == nil)
    }

    @Test func draggingAFolderMovesItWithItsWorkspaces() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let first = store.createGroup(containing: ids[1])
        let second = store.createGroup(containing: ids[2])
        // Rows: a, [first], b, [second], c

        store.moveGroup(second.id, to: 0)
        #expect(store.rows == [
            .workspace(ids[0], grouped: false),
            .group(second.id), .workspace(ids[2], grouped: true),
            .group(first.id), .workspace(ids[1], grouped: true),
        ])
        #expect(scratch.store().groups.map(\.id) == [second.id, first.id])
        // Out of range clamps to the end; an unknown folder changes nothing.
        store.moveGroup(second.id, to: 9)
        #expect(store.groups.map(\.id) == [first.id, second.id])
        store.moveGroup(UUID(), to: 0)
        #expect(store.groups.map(\.id) == [first.id, second.id])
    }

    @Test func folderDragPassesAFolderOnceItsMiddleIsCrossed() {
        // Rows: loose, [A], a1, a2, [B], [C], c1
        let blocks = [(start: 1, count: 3), (start: 4, count: 1), (start: 5, count: 2)]
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 0, translation: 0, rowHeight: 26) == 0)
        // A's middle (2.5) has to pass B's (4.5): two rows down.
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 0, translation: 40, rowHeight: 26) == 0)
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 0, translation: 60, rowHeight: 26) == 1)
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 0, translation: 500, rowHeight: 26) == 2)
        // C dragged up: its middle (6) passes B's (4.5) under two rows up, then A's.
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 2, translation: -30, rowHeight: 26) == 2)
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 2, translation: -50, rowHeight: 26) == 1)
        #expect(WorkspaceStore.folderDropIndex(blocks: blocks, source: 2, translation: -500, rowHeight: 26) == 0)
    }

    @Test func droppingUnderAClosedFolderAddsToItsEnd() throws {
        let scratch = Scratch()
        let store = scratch.store()
        let ids = try threeWorkspaces(scratch, store)
        let group = store.createGroup(containing: ids[2])
        store.setCollapsed(true, group: group.id)
        // Rows: a, b, [folder]
        store.moveWorkspace(ids[0], toRow: 2)
        #expect(store.contexts.map(\.id) == [ids[1], ids[2], ids[0]])
        #expect(store.members(of: group.id) == [ids[2], ids[0]])
    }

    @Test func aClosedFolderShowsItsStrongestMark() {
        var attention = WorkspaceAttention()
        let a = UUID(), b = UUID(), c = UUID()
        #expect(attention.mark(forAny: [a, b]) == nil)
        attention.noteFinished(a, exitCode: 0, active: nil)
        attention.servers[b] = 5173
        #expect(attention.mark(forAny: [a, b]) == .server(port: 5173))
        attention.noteWaiting(c, active: nil)
        #expect(attention.mark(forAny: [a, b, c]) == .waiting)
    }
}
