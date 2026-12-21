import Foundation
import Testing
@testable import Ghostty

@MainActor
struct WorkspaceSavingTests {
    private let url = URL(fileURLWithPath: "/dev/null/window.json")

    /// Counts the saves a state asks for, with a short wait in place of the usual second.
    private func counting(_ state: WorkspaceState) -> () -> Int {
        final class Count { var value = 0 }
        let count = Count()
        state.startSaving(to: url, debounce: 0.02) { _, _, _ in count.value += 1 }
        return { count.value }
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(150))
    }

    @Test func startingAsksForNoSave() async throws {
        let state = WorkspaceState()
        let saves = counting(state)
        try await settle()
        #expect(saves() == 0)
    }

    @Test func attentionAndTitlebarHeightAskForNoSave() async throws {
        let state = WorkspaceState()
        let saves = counting(state)
        state.attention.noteWaiting(UUID(), active: nil)
        state.attention.working = [UUID()]
        state.titlebarHeight = 38
        try await settle()
        #expect(saves() == 0)
    }

    @Test func savedFieldsAskForOneSaveTogether() async throws {
        let state = WorkspaceState()
        let saves = counting(state)
        state.railVisible = false
        state.workbenchWidth = 500
        state.activate(UUID())
        try await settle()
        #expect(saves() == 1)
    }

    @Test func aNewWorkbenchTabAsksForASave() async throws {
        let state = WorkspaceState()
        let saves = counting(state)
        _ = state.addBrowserTab(for: UUID())
        try await settle()
        #expect(saves() == 1)
    }

    @Test func aRequestAsksForASave() async throws {
        let state = WorkspaceState()
        let saves = counting(state)
        state.setNeedsSave()
        try await settle()
        #expect(saves() == 1)
    }

    // MARK: Writer

    private func writer() -> (WorkspaceSnapshotWriter, () -> [Data]) {
        final class Written { var files: [Data] = [] }
        let written = Written()
        return (WorkspaceSnapshotWriter { data, _ in written.files.append(data) }, { written.files })
    }

    @Test func anUnchangedWindowIsWrittenOnce() {
        let (writer, files) = writer()
        let snapshot = WorkspaceSnapshot(activeContext: UUID(), railVisible: true, workbenchWidth: 420)
        writer.write(snapshot, to: url, wait: true)
        writer.write(snapshot, to: url, wait: true)
        #expect(files().count == 1)
    }

    @Test func aChangedWindowIsWrittenAgain() {
        let (writer, files) = writer()
        var snapshot = WorkspaceSnapshot(activeContext: UUID(), railVisible: true, workbenchWidth: 420)
        writer.write(snapshot, to: url, wait: true)
        snapshot.railVisible = false
        writer.write(snapshot, to: url, wait: true)
        #expect(files().count == 2)
        #expect(files().first != files().last)
    }

    @Test func aFailedWriteIsTriedAgain() {
        final class Attempts { var value = 0 }
        let attempts = Attempts()
        let writer = WorkspaceSnapshotWriter { _, _ in
            attempts.value += 1
            if attempts.value == 1 { throw CocoaError(.fileWriteNoPermission) }
        }
        let snapshot = WorkspaceSnapshot(activeContext: UUID(), railVisible: true, workbenchWidth: 420)
        writer.write(snapshot, to: url, wait: true)
        writer.write(snapshot, to: url, wait: true)
        writer.write(snapshot, to: url, wait: true)
        #expect(attempts.value == 2)
    }

    @Test func writesInTheBackgroundArriveInOrder() {
        let (writer, files) = writer()
        var snapshot = WorkspaceSnapshot(activeContext: UUID(), railVisible: true, workbenchWidth: 420)
        writer.write(snapshot, to: url)
        snapshot.workbenchWidth = 500
        // The waiting write runs after the one queued before it.
        writer.write(snapshot, to: url, wait: true)
        #expect(files().count == 2)
    }
}
