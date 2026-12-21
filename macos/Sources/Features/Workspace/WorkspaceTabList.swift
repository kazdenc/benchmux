import Foundation

/// An ordered list of tabs with one selected, as shown in a context's tab strip.
/// Generic over the tab's content so the selection rules can be tested without terminals.
struct WorkspaceTabList<Item> {
    struct Tab: Identifiable {
        let id: UUID
        var item: Item
    }

    private(set) var tabs: [Tab] = []
    private(set) var selectedID: UUID?

    var isEmpty: Bool { tabs.isEmpty }

    var selectedIndex: Int? {
        guard let selectedID else { return nil }
        return tabs.firstIndex { $0.id == selectedID }
    }

    var selected: Tab? {
        selectedIndex.map { tabs[$0] }
    }

    func index(of id: UUID) -> Int? {
        tabs.firstIndex { $0.id == id }
    }

    /// Inserts a tab right after the selected one, or at the end when nothing is
    /// selected, and selects it.
    @discardableResult
    mutating func insert(_ item: Item, id: UUID = UUID()) -> UUID {
        let position = selectedIndex.map { $0 + 1 } ?? tabs.count
        tabs.insert(Tab(id: id, item: item), at: position)
        selectedID = id
        return id
    }

    mutating func select(_ id: UUID) {
        guard index(of: id) != nil else { return }
        selectedID = id
    }

    /// Selects the tab at a 1-based position. A position past the end selects the last tab.
    mutating func select(position: Int) {
        guard position >= 1, !tabs.isEmpty else { return }
        selectedID = tabs[min(position, tabs.count) - 1].id
    }

    /// Selects a neighbor, wrapping at either end.
    mutating func selectNeighbor(offset: Int) {
        guard let current = selectedIndex, !tabs.isEmpty else { return }
        let count = tabs.count
        selectedID = tabs[((current + offset) % count + count) % count].id
    }

    mutating func selectLast() {
        selectedID = tabs.last?.id
    }

    /// Moves the selected tab by `amount` places, stopping at either end.
    mutating func moveSelected(by amount: Int) {
        guard let current = selectedIndex else { return }
        let target = min(max(current + amount, 0), tabs.count - 1)
        guard target != current else { return }
        let tab = tabs.remove(at: current)
        tabs.insert(tab, at: target)
    }

    /// Moves a tab to an index in the list as it stands once the tab is taken out.
    /// The selection stays with the same tab.
    mutating func move(_ id: UUID, to target: Int) {
        guard let current = index(of: id) else { return }
        let tab = tabs.remove(at: current)
        tabs.insert(tab, at: min(max(target, 0), tabs.count))
    }

    /// Where a tab dragged sideways lands: after every other tab whose middle it has passed.
    /// `midXs` holds each tab's middle in order; the result is a `move(_:to:)` index.
    static func dropIndex(midXs: [CGFloat], source: Int, translation: CGFloat) -> Int {
        guard midXs.indices.contains(source) else { return source }
        let moved = midXs[source] + translation
        return midXs.enumerated().filter { $0.offset != source && $0.element < moved }.count
    }

    /// Which way an item steps aside while another is dragged from `source` to `target`:
    /// -1 back a place, +1 forward a place, 0 not at all. The dragged item itself never steps.
    static func shift(of index: Int, source: Int, target: Int) -> Int {
        if source < target, index > source, index <= target { return -1 }
        if target < source, index >= target, index < source { return 1 }
        return 0
    }

    /// Removes a tab. When it was selected, the tab to its right takes the selection,
    /// or the one to its left when it was last.
    @discardableResult
    mutating func remove(_ id: UUID) -> Item? {
        guard let index = index(of: id) else { return nil }
        let removed = tabs.remove(at: index)
        if selectedID == id {
            selectedID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
        return removed.item
    }

    mutating func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = index(of: id) else { return }
        change(&tabs[index].item)
    }
}
