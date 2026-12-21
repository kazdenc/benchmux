import Foundation
import Testing
@testable import Ghostty

struct WorkbenchTabsTests {
    private let page = URL(string: "http://localhost:5173/")!
    private let docs = URL(string: "https://docs.example.com/")!

    @Test func startsWithWhatTheProjectHas() {
        let both = WorkbenchTabs(sides: [.simulator, .browser], previewURL: page)
        #expect(both.entries.map(\.tab) == [.simulator, .browser(page)])
        #expect(both.selected?.tab == .simulator)
        #expect(WorkbenchTabs(sides: [.simulator]).entries.map(\.tab) == [.simulator])
        #expect(WorkbenchTabs(sides: [.browser]).entries.map(\.tab) == [.browser(nil)])
        #expect(WorkbenchTabs(sides: []).entries.map(\.tab) == [.browser(nil)])
    }

    @Test func addPutsTheTabAfterTheSelectedOneAndSelectsIt() {
        var tabs = WorkbenchTabs(sides: [.simulator, .browser], previewURL: page)
        let first = tabs.addBrowser(docs)
        #expect(tabs.entries.map(\.tab) == [.simulator, .browser(docs), .browser(page)])
        #expect(tabs.selectedID == first)
        tabs.addBrowser()
        #expect(tabs.entries.map(\.tab) == [.simulator, .browser(docs), .browser(nil), .browser(page)])
    }

    @Test func closeSelectsTheNeighborAndKeepsTheSimulatorAndALoneTab() throws {
        var tabs = WorkbenchTabs(sides: [.simulator, .browser], previewURL: page)
        let simulator = try #require(tabs.entries.first?.id)
        #expect(!tabs.canClose(simulator))
        let result1 = tabs.close(simulator)
        #expect(!result1)

        let middle = tabs.addBrowser(docs)
        let last = tabs.addBrowser()
        tabs.select(middle)
        let result2 = tabs.close(middle)
        #expect(result2)
        #expect(tabs.selectedID == last)
        let result3 = tabs.close(last)
        #expect(result3)
        #expect(tabs.selected?.tab == .browser(page))

        // A project with no simulator keeps its last page.
        var web = WorkbenchTabs(sides: [.browser], previewURL: page)
        let only = try #require(web.entries.first?.id)
        #expect(!web.canClose(only))
        let result4 = web.close(only)
        #expect(!result4)
        #expect(web.entries.count == 1)
    }

    @Test func closingAnUnselectedTabKeepsTheSelection() throws {
        var tabs = WorkbenchTabs(sides: [.browser], previewURL: page)
        let other = tabs.addBrowser(docs)
        let first = try #require(tabs.entries.first?.id)
        tabs.select(first)
        tabs.close(other)
        #expect(tabs.selectedID == first)
    }

    @Test func neighborsWrapAndTheSimulatorIsSelectable() {
        var tabs = WorkbenchTabs(sides: [.simulator, .browser], previewURL: page)
        tabs.selectNeighbor(offset: -1)
        #expect(tabs.selected?.tab == .browser(page))
        tabs.selectNeighbor(offset: 1)
        #expect(tabs.selected?.tab == .simulator)
        tabs.selectNeighbor(offset: 1)
        let result5 = tabs.selectSimulator()
        #expect(result5)
        #expect(tabs.selected?.tab == .simulator)
        var web = WorkbenchTabs(sides: [.browser])
        let result6 = web.selectSimulator()
        #expect(!result6)
    }

    @Test func urlsAreRecordedForBrowserTabsOnly() throws {
        var tabs = WorkbenchTabs(sides: [.simulator, .browser])
        let simulator = try #require(tabs.entries.first?.id)
        let browser = try #require(tabs.browsers.first?.id)
        tabs.setURL(docs, for: browser)
        tabs.setURL(docs, for: simulator)
        #expect(tabs.entries.map(\.tab) == [.simulator, .browser(docs)])
    }

    @Test func reconcileFollowsTheProject() {
        var tabs = WorkbenchTabs(sides: [.browser], previewURL: page)
        tabs.reconcile(hasXcode: true)
        #expect(tabs.entries.map(\.tab) == [.simulator, .browser(page)])
        #expect(tabs.selected?.tab == .browser(page))

        var native = WorkbenchTabs(sides: [.simulator])
        native.reconcile(hasXcode: false)
        #expect(native.entries.map(\.tab) == [.browser(nil)])
        #expect(native.selected?.tab == .browser(nil))
    }
}
