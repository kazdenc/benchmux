import Foundation

/// What a workspace window looked like, saved so the next launch can bring it back:
/// the panels, the workspace on screen and every workspace's tabs.
struct WorkspaceSnapshot: Codable, Equatable {
    /// One workspace's tabs, left to right.
    struct Tabs: Codable, Equatable {
        var context: WorkspaceContext.ID
        /// Each tab's split tree as the JSON `SplitTree` writes: its panes, their sizes and
        /// working folders. Kept encoded so a workspace's shells start only when it is opened.
        var trees: [Data]
        /// Position of the selected tab.
        var selected: Int
        /// Agents the panes were running, to reopen their conversations.
        var agents: [WorkspacePaneAgent] = []

        init(context: WorkspaceContext.ID, trees: [Data], selected: Int, agents: [WorkspacePaneAgent] = []) {
            self.context = context
            self.trees = trees
            self.selected = selected
            self.agents = agents
        }

        /// Windows saved before agents were recorded have none; ones that can't be read are skipped.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            context = try container.decode(UUID.self, forKey: .context)
            trees = try container.decode([Data].self, forKey: .trees)
            selected = (try? container.decodeIfPresent(Int.self, forKey: .selected)) ?? 0
            agents = ((try? container.decodeIfPresent([WorkspaceLossy<WorkspacePaneAgent>].self, forKey: .agents)) ?? [])
                .compactMap(\.value)
        }

        /// What each restored pane types into its new shell, by pane.
        var initialInput: [UUID: String] {
            Dictionary(agents.map { ($0.pane, $0.resumeCommand + "\n") }, uniquingKeysWith: { first, _ in first })
        }
    }

    var activeContext: WorkspaceContext.ID?
    var railVisible = true
    var workbenchWidth: Double = 420
    /// Workbench shown or hidden, for workspaces where the user chose.
    var workbenchShown: [WorkspaceContext.ID: Bool] = [:]
    /// Each workspace's workbench tabs, for workspaces opened in this window.
    var workbenchTabs: [WorkspaceContext.ID: WorkbenchTabs] = [:]
    var tabs: [Tabs] = []

    init(
        activeContext: WorkspaceContext.ID? = nil,
        railVisible: Bool = true,
        workbenchWidth: Double = 420,
        workbenchShown: [WorkspaceContext.ID: Bool] = [:],
        workbenchTabs: [WorkspaceContext.ID: WorkbenchTabs] = [:],
        tabs: [Tabs] = []
    ) {
        self.activeContext = activeContext
        self.railVisible = railVisible
        self.workbenchWidth = workbenchWidth
        self.workbenchShown = workbenchShown
        self.workbenchTabs = workbenchTabs
        self.tabs = tabs
    }

    /// Reads a window saved by any version of the app: a field that is missing or can't
    /// be read takes its default, and a workspace's tabs that can't be read are skipped.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeContext = try? container.decodeIfPresent(UUID.self, forKey: .activeContext)
        railVisible = (try? container.decodeIfPresent(Bool.self, forKey: .railVisible)) ?? true
        workbenchWidth = (try? container.decodeIfPresent(Double.self, forKey: .workbenchWidth)) ?? 420
        workbenchShown = (try? container.decodeIfPresent([UUID: Bool].self, forKey: .workbenchShown)) ?? [:]
        // A workspace whose tabs can't be read starts with the tabs its project calls for.
        workbenchTabs = ((try? container.decodeIfPresent([UUID: WorkspaceLossy<WorkbenchTabs>].self, forKey: .workbenchTabs)) ?? [:])
            .compactMapValues(\.value)
        tabs = ((try? container.decodeIfPresent([WorkspaceLossy<Tabs>].self, forKey: .tabs)) ?? [])
            .compactMap(\.value)
    }

    /// The snapshot without workspaces that no longer exist or have no tabs. The active
    /// workspace falls back to the first one left with tabs.
    func pruned(to known: Set<WorkspaceContext.ID>) -> WorkspaceSnapshot {
        var result = self
        var seen = Set<WorkspaceContext.ID>()
        result.tabs = tabs.filter { known.contains($0.context) && !$0.trees.isEmpty && seen.insert($0.context).inserted }
        result.workbenchShown = workbenchShown.filter { known.contains($0.key) }
        result.workbenchTabs = workbenchTabs.filter { known.contains($0.key) }
        if let active = activeContext, known.contains(active) {
            result.activeContext = active
        } else {
            result.activeContext = result.tabs.first?.context
        }
        return result
    }

    func tabs(for context: WorkspaceContext.ID) -> Tabs? {
        tabs.first { $0.context == context }
    }

    // MARK: File

    private struct File: Codable {
        var version: Int
        var window: WorkspaceSnapshot
    }

    static func load(from url: URL) -> WorkspaceSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONDecoder().decode(File.self, from: data))?.window
    }

    /// The file's bytes. Keys are sorted, so the same window always gives the same bytes.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(File(version: 1, window: self))
    }

    func save(to url: URL, fileManager: FileManager = .default) throws {
        try Self.store(try encoded(), at: url, fileManager: fileManager)
    }

    static func store(_ data: Data, at url: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Next to the list of workspaces in Application Support.
    static func defaultFileURL() -> URL {
        WorkspaceStore.defaultFileURL().deletingLastPathComponent().appendingPathComponent("window.json")
    }
}

/// Writes a window's snapshots off the main thread, and only when the bytes differ from
/// the last ones written.
final class WorkspaceSnapshotWriter {
    private let queue = DispatchQueue(label: "workspace.snapshot", qos: .utility)
    private let store: (Data, URL) throws -> Void
    /// The bytes last written. Read and set on `queue` only.
    private var written: Data?

    init(store: @escaping (Data, URL) throws -> Void = { try WorkspaceSnapshot.store($0, at: $1) }) {
        self.store = store
    }

    /// `wait` holds the caller until the file is on disk, for the save at quit.
    func write(_ snapshot: WorkspaceSnapshot, to url: URL, wait: Bool = false) {
        let work = { [self] in
            guard let data = try? snapshot.encoded(), data != written else { return }
            // A failed write is tried again at the next save.
            if (try? store(data, url)) != nil { written = data }
        }
        if wait {
            queue.sync(execute: work)
        } else {
            queue.async(execute: work)
        }
    }
}
