import Foundation

/// A workspace's workbench tabs: the simulator first when the project has an Xcode
/// project, then any number of browser tabs. One is selected.
struct WorkbenchTabs: Equatable {
    enum Tab: Equatable {
        case simulator
        /// A browser page and the address it last loaded.
        case browser(URL?)

        var isBrowser: Bool { if case .browser = self { return true } else { return false } }
    }

    struct Entry: Equatable, Identifiable {
        let id: UUID
        var tab: Tab
    }

    private(set) var entries: [Entry] = []
    private(set) var selectedID: UUID?

    /// The tabs a project starts with: the simulator for an Xcode project, and one browser
    /// page, at `previewURL`, for a web project or anything that is neither.
    init(sides: [WorkbenchSide], previewURL: URL? = nil) {
        if sides.contains(.simulator) { entries.append(Entry(id: UUID(), tab: .simulator)) }
        if sides.contains(.browser) { entries.append(Entry(id: UUID(), tab: .browser(previewURL))) }
        if entries.isEmpty { entries.append(Entry(id: UUID(), tab: .browser(previewURL))) }
        selectedID = entries.first?.id
    }

    init(entries: [Entry], selectedID: UUID?) {
        self.entries = entries
        self.selectedID = entries.contains { $0.id == selectedID } ? selectedID : entries.first?.id
    }

    var selected: Entry? { entries.first { $0.id == selectedID } }

    var hasSimulator: Bool { entries.contains { $0.tab == .simulator } }

    var browsers: [Entry] { entries.filter(\.tab.isBrowser) }

    mutating func select(_ id: UUID) {
        guard entries.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    /// Selects the simulator tab. Returns false when there is none.
    @discardableResult
    mutating func selectSimulator() -> Bool {
        guard let simulator = entries.first(where: { $0.tab == .simulator }) else { return false }
        selectedID = simulator.id
        return true
    }

    /// Selects a neighbor, wrapping at either end.
    mutating func selectNeighbor(offset: Int) {
        guard let current = entries.firstIndex(where: { $0.id == selectedID }) else { return }
        let count = entries.count
        selectedID = entries[((current + offset) % count + count) % count].id
    }

    /// Adds a browser tab right after the selected one and selects it.
    @discardableResult
    mutating func addBrowser(_ url: URL? = nil, id: UUID = UUID()) -> UUID {
        let position = entries.firstIndex { $0.id == selectedID }.map { $0 + 1 } ?? entries.count
        entries.insert(Entry(id: id, tab: .browser(url)), at: position)
        selectedID = id
        return id
    }

    /// Whether a tab shows a close button: every browser tab except a lone one, which
    /// has nothing to fall back to.
    func canClose(_ id: UUID) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }), entry.tab.isBrowser else { return false }
        return entries.count > 1
    }

    /// Closes a browser tab. The tab to its right takes the selection, or the one to its
    /// left when it was last. The simulator and a lone browser tab stay.
    @discardableResult
    mutating func close(_ id: UUID) -> Bool {
        guard canClose(id), let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        entries.remove(at: index)
        if selectedID == id { selectedID = entries[min(index, entries.count - 1)].id }
        return true
    }

    /// Records the address a browser tab loaded.
    mutating func setURL(_ url: URL, for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].tab.isBrowser else { return }
        entries[index].tab = .browser(url)
    }

    /// Follows what the project holds now: the simulator tab comes or goes with its Xcode
    /// project, and a workbench left with nothing gets an empty browser tab.
    mutating func reconcile(hasXcode: Bool) {
        if hasXcode, !hasSimulator {
            entries.insert(Entry(id: UUID(), tab: .simulator), at: 0)
        } else if !hasXcode, hasSimulator {
            entries.removeAll { $0.tab == .simulator }
        }
        if entries.isEmpty { entries.append(Entry(id: UUID(), tab: .browser(nil))) }
        if !entries.contains(where: { $0.id == selectedID }) { selectedID = entries.first?.id }
    }
}

// MARK: Saved form

extension WorkbenchTabs: Codable {
    /// Saved as plain fields so an older or newer build can skip what it can't read.
    private struct SavedEntry: Codable {
        var id: UUID
        var kind: String
        var url: URL?
    }

    private enum CodingKeys: String, CodingKey {
        case entries
        case selected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let saved = ((try? container.decodeIfPresent([WorkspaceLossy<SavedEntry>].self, forKey: .entries)) ?? [])
            .compactMap(\.value)
        let entries: [Entry] = saved.compactMap { entry in
            switch entry.kind {
            case "simulator": return Entry(id: entry.id, tab: .simulator)
            case "browser": return Entry(id: entry.id, tab: .browser(entry.url))
            default: return nil
            }
        }
        let selected = try? container.decodeIfPresent(UUID.self, forKey: .selected)
        self.init(entries: entries, selectedID: selected)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let saved = entries.map { entry -> SavedEntry in
            switch entry.tab {
            case .simulator: return SavedEntry(id: entry.id, kind: "simulator")
            case .browser(let url): return SavedEntry(id: entry.id, kind: "browser", url: url)
            }
        }
        try container.encode(saved, forKey: .entries)
        try container.encodeIfPresent(selectedID, forKey: .selected)
    }
}
