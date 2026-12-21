import Foundation
import Testing
@testable import Ghostty

struct WorkspaceAgentCacheTests {
    private let pane = UUID()
    private let other = UUID()
    private let start = Date(timeIntervalSince1970: 1_000)

    /// Counts how often the system would have been asked.
    private final class Lookup {
        var asked = 0
        var answer: WorkspacePaneAgent.Tool? = .claude

        func callAsFunction(_ pid: Int, _ pane: UUID) -> WorkspacePaneAgent? {
            asked += 1
            return answer.map { WorkspacePaneAgent(pane: pane, tool: $0, session: nil) }
        }
    }

    @Test func theSameProcessIsAskedAboutOnce() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        for second in 0..<10 {
            let agent = cache.agent(
                pane: pane, pid: 42, now: start.addingTimeInterval(Double(second) * 2), lookup: lookup.callAsFunction)
            #expect(agent?.tool == .claude)
        }
        #expect(lookup.asked == 1)
    }

    @Test func aPaneWithNoAgentIsRememberedToo() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        lookup.answer = nil
        #expect(cache.agent(pane: pane, pid: 42, now: start, lookup: lookup.callAsFunction) == nil)
        #expect(cache.agent(pane: pane, pid: 42, now: start.addingTimeInterval(2), lookup: lookup.callAsFunction) == nil)
        #expect(lookup.asked == 1)
    }

    @Test func aNewForegroundProcessIsAskedAbout() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        _ = cache.agent(pane: pane, pid: 42, now: start, lookup: lookup.callAsFunction)
        lookup.answer = .codex
        let agent = cache.agent(pane: pane, pid: 43, now: start.addingTimeInterval(2), lookup: lookup.callAsFunction)
        #expect(agent?.tool == .codex)
        #expect(lookup.asked == 2)
    }

    @Test func anAnswerAgesOut() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        _ = cache.agent(pane: pane, pid: 42, now: start, lookup: lookup.callAsFunction)
        let later = start.addingTimeInterval(WorkspaceAgentCache.maxAge)
        _ = cache.agent(pane: pane, pid: 42, now: later, lookup: lookup.callAsFunction)
        #expect(lookup.asked == 2)
    }

    @Test func panesAreKeptApart() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        _ = cache.agent(pane: pane, pid: 42, now: start, lookup: lookup.callAsFunction)
        _ = cache.agent(pane: other, pid: 42, now: start, lookup: lookup.callAsFunction)
        #expect(lookup.asked == 2)
    }

    @Test func aClosedPaneIsForgotten() {
        var cache = WorkspaceAgentCache()
        let lookup = Lookup()
        _ = cache.agent(pane: pane, pid: 42, now: start, lookup: lookup.callAsFunction)
        _ = cache.agent(pane: other, pid: 7, now: start, lookup: lookup.callAsFunction)
        cache.prune(keeping: [other])
        #expect(cache.count == 1)
        _ = cache.agent(pane: pane, pid: 42, now: start.addingTimeInterval(2), lookup: lookup.callAsFunction)
        #expect(lookup.asked == 3)
    }

    @Test func theScanSlowsWhileTheAppIsBehind() {
        #expect(WorkspaceAgentCache.scanInterval(appActive: true) == 2)
        #expect(WorkspaceAgentCache.scanInterval(appActive: false) == 10)
    }
}
