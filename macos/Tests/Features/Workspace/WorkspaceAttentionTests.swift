import Combine
import Foundation
import Testing
@testable import Ghostty

struct WorkspaceAttentionTests {
    let first = UUID()
    let second = UUID()

    @Test func bellInBackgroundContextMeansWaiting() {
        var attention = WorkspaceAttention()
        attention.noteWaiting(second, active: first)
        #expect(attention.mark(for: second) == .waiting)
        #expect(attention.mark(for: first) == nil)
    }

    @Test func eventsInActiveContextAreIgnored() {
        var attention = WorkspaceAttention()
        attention.noteWaiting(first, active: first)
        attention.noteFinished(first, exitCode: 1, active: first)
        #expect(attention.mark(for: first) == nil)
    }

    @Test func exitCodeSplitsFailedFromFinished() {
        var attention = WorkspaceAttention()
        attention.noteFinished(first, exitCode: 0, active: nil)
        attention.noteFinished(second, exitCode: -1, active: nil)
        #expect(attention.mark(for: first) == .finished)
        #expect(attention.mark(for: second) == .finished)
        // A failure replaces a success, and a later success leaves the failure standing.
        attention.noteFinished(first, exitCode: 2, active: nil)
        attention.noteFinished(first, exitCode: 0, active: nil)
        #expect(attention.mark(for: first) == .failed)
    }

    @Test func strongestMarkWins() {
        var attention = WorkspaceAttention()
        attention.noteFinished(first, exitCode: 0, active: nil)
        #expect(attention.mark(for: first) == .finished)
        attention.working = [first]
        #expect(attention.mark(for: first) == .working)
        attention.servers[first] = 5760
        #expect(attention.mark(for: first) == .server(port: 5760))
        attention.noteFinished(first, exitCode: 1, active: nil)
        #expect(attention.mark(for: first) == .failed)
        attention.noteWaiting(first, active: nil)
        #expect(attention.mark(for: first) == .waiting)
    }

    @Test func openingClearsOnlyWhatHappenedAway() {
        var attention = WorkspaceAttention()
        attention.noteWaiting(first, active: nil)
        attention.noteWaiting(second, active: nil)
        attention.servers[first] = 3000
        attention.open(first)
        #expect(attention.mark(for: first) == .server(port: 3000))
        #expect(attention.mark(for: second) == .waiting)
    }

    @Test func markedUnreadShowsOverAServerUntilOpened() {
        var attention = WorkspaceAttention()
        attention.servers[first] = 3000
        #expect(!attention.isUnread(first))
        attention.markUnread(first)
        #expect(attention.isUnread(first))
        #expect(attention.mark(for: first) == .unread)
        #expect(attention.mark(forAny: [first, second]) == .unread)
        attention.open(first)
        #expect(!attention.isUnread(first))
        #expect(attention.mark(for: first) == .server(port: 3000))
    }

    @Test func forgetClearsEverything() {
        var attention = WorkspaceAttention()
        attention.noteWaiting(first, active: nil)
        attention.working = [first]
        attention.servers[first] = 3000
        attention.forget(first)
        #expect(attention == WorkspaceAttention())
    }

    @Test func activatingClearsWaiting() {
        let state = WorkspaceState()
        state.attention.noteWaiting(first, active: nil)
        state.activate(first)
        #expect(state.attention.mark(for: first) == nil)
    }

    @Test func agentIsWorkingWhileItsTextChanges() {
        let state = WorkspaceState()
        let tab = UUID()
        let pane = UUID()
        let look = { (text: String) in
            state.noteAgentPanes([.init(context: self.first, tab: tab, pane: pane, text: text)])
        }
        look("Kneading… (1s)")
        // The first look has nothing to compare with.
        #expect(state.attention.working.isEmpty)
        look("Kneading… (3s)")
        #expect(state.attention.working == [first])
        #expect(state.tabAttention.working == [tab])
        look("Kneading… (3s)")
        #expect(state.attention.working.isEmpty)
        #expect(state.tabAttention.working.isEmpty)
    }

    @Test func aMarkRedrawsTheMarksAndNotTheWindow() {
        let state = WorkspaceState()
        var window = 0
        var marks = 0
        let observers = [
            state.objectWillChange.sink { window += 1 },
            state.attentionModel.objectWillChange.sink { marks += 1 },
        ]
        state.attention.noteWaiting(first, active: nil)
        state.attention.working = [second]
        #expect(window == 0)
        #expect(marks == 2)
        // A change to the window itself still redraws it.
        state.railVisible = false
        #expect(window == 1)
        _ = observers
    }

    @Test func theSimulatorPictureRedrawsOnlyWhileItCanBeSeen() {
        #expect(SimulatorMirrorView.shouldRedraw(live: true, hasSurface: true, windowVisible: true))
        #expect(!SimulatorMirrorView.shouldRedraw(live: true, hasSurface: true, windowVisible: false))
        #expect(!SimulatorMirrorView.shouldRedraw(live: false, hasSurface: true, windowVisible: true))
        #expect(!SimulatorMirrorView.shouldRedraw(live: true, hasSurface: false, windowVisible: true))
    }
}
