import Foundation
import Testing
@testable import Ghostty

/// Files as earlier builds wrote them, kept word for word. A change to the saved format
/// adds a fixture here; none is ever edited or removed, so every build reads every file a
/// build before it wrote.
struct WorkspaceSavedFilesTests {
    private func scratchFile(_ name: String, _ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func store(_ text: String) throws -> (store: WorkspaceStore, file: URL) {
        let file = try scratchFile("workspace.json", text)
        return (WorkspaceStore(fileURL: file, homeFolder: URL(fileURLWithPath: "/Users/me")), file)
    }

    // MARK: workspace.json

    /// Phase 2: folder, id and kind only.
    @Test func readsTheFirstSavedFormat() throws {
        let (store, _) = try store(#"""
        {
          "contexts" : [
            {
              "folder" : "file:///Users/me/Lab/ios/Ergbook/",
              "id" : "C280D4B0-9BD0-47C0-BD2E-144EC2B94A27",
              "kind" : "xcode"
            }
          ],
          "version" : 2
        }
        """#)
        let context = try #require(store.contexts.first)
        #expect(context.id == UUID(uuidString: "C280D4B0-9BD0-47C0-BD2E-144EC2B94A27"))
        #expect(context.folder?.path == "/Users/me/Lab/ios/Ergbook")
        #expect(context.kind == .xcode)
        #expect(context.name == "Ergbook")
        #expect(context.schemeName == nil)
    }

    /// 2026-12-19: every field a context has today.
    @Test func readsTheFormatWithNamesPreviewSimulatorAndScheme() throws {
        let (store, _) = try store(#"""
        {"contexts":[
          {"customName":"Reels","folder":"file:///Users/me/Lab/web/reel-studio/","id":"11111111-1111-1111-1111-111111111111","kind":"web","previewURL":"http://localhost:5173/"},
          {"folder":"file:///Users/me/Lab/ios/Ergbook/","id":"22222222-2222-2222-2222-222222222222","kind":"xcode","schemeName":"Rowing","simulatorName":"Lab-Ergbook"},
          {"folder":"file:///Users/me/Core/","id":"33333333-3333-3333-3333-333333333333","kind":"other"}
        ],"version":2}
        """#)
        #expect(store.contexts.map(\.name) == ["Reels", "Ergbook", "Core"])
        #expect(store.contexts[0].previewURL?.absoluteString == "http://localhost:5173/")
        #expect(store.contexts[1].simulatorName == "Lab-Ergbook")
        #expect(store.contexts[1].schemeName == "Rowing")
        #expect(store.contexts.map(\.kind) == [.web, .xcode, .other])
    }

    /// A newer build may add fields and kinds. An older build still shows the rail.
    @Test func readsAFileFromANewerBuild() throws {
        let (store, _) = try store(#"""
        {"contexts":[
          {"folder":"file:///Users/me/a/","id":"11111111-1111-1111-1111-111111111111","kind":"android","pinned":true},
          {"folder":"file:///Users/me/b/","id":"22222222-2222-2222-2222-222222222222","kind":"web","previewURL":{"url":"http://x","zoom":2}}
        ],"layout":{"rail":"wide"},"version":9}
        """#)
        #expect(store.contexts.map(\.name) == ["a", "b"])
        #expect(store.contexts[0].kind == .other)
        #expect(store.contexts[1].previewURL == nil)
    }

    @Test func oneBadEntryDoesNotEmptyTheRail() throws {
        let (store, _) = try store(#"""
        {"contexts":[
          {"folder":"file:///Users/me/a/","id":"not a uuid","kind":"web"},
          "junk",
          {"folder":"file:///Users/me/b/","id":"22222222-2222-2222-2222-222222222222","kind":"web"}
        ],"version":2}
        """#)
        #expect(store.contexts.map(\.name) == ["b"])
    }

    @Test func anUnreadableFileIsKeptBeforeItIsOverwritten() throws {
        let (store, file) = try store("{ this is not json")
        #expect(store.contexts.isEmpty)
        let copy = WorkspaceStore.unreadableCopyURL(for: file)
        #expect(copy.lastPathComponent == "workspace.unreadable.json")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "{ this is not json")
    }

    // MARK: window.json

    /// 2026-12-19: the first saved window. Trees are base64 of the `SplitTree` JSON.
    @Test func readsTheFirstSavedWindow() throws {
        let file = try scratchFile("window.json", #"""
        {"version":1,"window":{"activeContext":"C280D4B0-9BD0-47C0-BD2E-144EC2B94A27","railVisible":false,"tabs":[{"context":"C280D4B0-9BD0-47C0-BD2E-144EC2B94A27","selected":1,"trees":["dHJlZSBvbmU=","dHJlZSB0d28="]}],"workbenchShown":["C280D4B0-9BD0-47C0-BD2E-144EC2B94A27",true],"workbenchWidth":388}}
        """#)
        let id = try #require(UUID(uuidString: "C280D4B0-9BD0-47C0-BD2E-144EC2B94A27"))
        #expect(WorkspaceSnapshot.load(from: file) == WorkspaceSnapshot(
            activeContext: id,
            railVisible: false,
            workbenchWidth: 388,
            workbenchShown: [id: true],
            tabs: [.init(context: id, trees: [Data("tree one".utf8), Data("tree two".utf8)], selected: 1)]))
    }

    /// Missing fields take defaults; unknown ones and unreadable tabs are skipped.
    @Test func readsAWindowWithMissingUnknownAndBadParts() throws {
        let file = try scratchFile("window.json", #"""
        {"version":7,"window":{"zoom":2,"railVisible":"yes","tabs":[
          {"context":"oops","selected":0,"trees":[]},
          {"context":"22222222-2222-2222-2222-222222222222","selected":0,"trees":["dHJlZSBvbmU="],"pinned":true}
        ]}}
        """#)
        let snapshot = try #require(WorkspaceSnapshot.load(from: file))
        #expect(snapshot.railVisible)
        #expect(snapshot.workbenchWidth == 420)
        #expect(snapshot.activeContext == nil)
        #expect(snapshot.tabs.map(\.context.uuidString) == ["22222222-2222-2222-2222-222222222222"])
    }

    /// 2026-12-19: tabs also name the agents their panes were running.
    @Test func readsAWindowWithAgents() throws {
        let file = try scratchFile("window.json", #"""
        {"version":1,"window":{"activeContext":"C280D4B0-9BD0-47C0-BD2E-144EC2B94A27","railVisible":true,"tabs":[{"agents":[{"pane":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","session":"7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7","tool":"claude"},{"pane":"BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB","tool":"codex"},{"pane":"CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC","tool":"gemini"}],"context":"C280D4B0-9BD0-47C0-BD2E-144EC2B94A27","selected":0,"trees":["dHJlZSBvbmU="]}],"workbenchShown":[],"workbenchWidth":420}}
        """#)
        let tabs = try #require(WorkspaceSnapshot.load(from: file)?.tabs.first)
        let a = try #require(UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA"))
        let b = try #require(UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"))
        // A tool this build doesn't know is skipped; its pane opens as a plain shell.
        #expect(tabs.agents.map(\.pane) == [a, b])
        #expect(tabs.initialInput == [
            a: "claude --resume 7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7\n",
            b: "codex resume --last\n",
        ])
    }
}

extension WorkspaceSavedFilesTests {
    /// 2026-12-20: rail folders, and the folder each context sits in.
    @Test func readsTheFormatWithFolders() throws {
        let (store, _) = try store(#"""
        {"contexts":[
          {"folder":"file:///Users/me/Lab/ios/Ergbook/","groupID":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","id":"11111111-1111-1111-1111-111111111111","kind":"xcode"},
          {"folder":"file:///Users/me/Core/","id":"22222222-2222-2222-2222-222222222222","kind":"other"},
          {"folder":"file:///Users/me/Lab/web/reel-studio/","groupID":"BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB","id":"33333333-3333-3333-3333-333333333333","kind":"web"}
        ],"groups":[
          {"collapsed":true,"id":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","name":"iOS"},
          {"collapsed":false,"id":"BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB","name":"Web"}
        ],"version":3}
        """#)
        #expect(store.groups.map(\.name) == ["iOS", "Web"])
        #expect(store.groups.map(\.collapsed) == [true, false])
        // Loose workspaces come first, then each folder's.
        #expect(store.contexts.map(\.name) == ["Core", "Ergbook", "reel-studio"])
        #expect(store.contexts[1].groupID == store.groups[0].id)
    }

    /// A folder that can't be read is dropped and its workspaces come out loose.
    @Test func readsFoldersWithBadParts() throws {
        let (store, _) = try store(#"""
        {"contexts":[
          {"folder":"file:///Users/me/a/","groupID":"CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC","id":"11111111-1111-1111-1111-111111111111","kind":"web"},
          {"folder":"file:///Users/me/b/","groupID":"DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD","id":"22222222-2222-2222-2222-222222222222","kind":"web"}
        ],"groups":[
          {"id":"oops","name":"Bad"},
          {"id":"DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD","name":"","color":"red"},
          "junk"
        ],"version":3}
        """#)
        #expect(store.groups.map(\.name) == [WorkspaceGroup.defaultName])
        #expect(store.contexts.map(\.name) == ["a", "b"])
        #expect(store.contexts[0].groupID == nil)
    }
}
