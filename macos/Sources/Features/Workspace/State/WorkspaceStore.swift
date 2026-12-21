import Foundation
import os

/// The app's bundle ID, which names its folder in Application Support, its log subsystem
/// and its notifications.
enum WorkspaceBundle {
    /// The release build's ID, and the prefix of every notification name.
    static let releaseID = "com.benchmux.bench"

    /// The running copy's ID. Debug builds have their own, so they keep their own files.
    static var id: String { Bundle.main.bundleIdentifier ?? releaseID }

    /// The site, where Help and the About window send people.
    static let website = URL(string: "https://benchmux.com")!

    /// What changed in each version.
    static let changes = URL(string: "https://benchmux.com/changelog")!

    /// The update feed. `dev release` writes it; installed copies read it.
    static let feed = "https://dl.benchmux.com/appcast.xml"
}

/// The app-wide list of contexts. Contexts that have mapped to a folder are saved as
/// JSON in Application Support; empty ones live only until the app quits.
final class WorkspaceStore: ObservableObject {
    static let shared = WorkspaceStore(fileURL: WorkspaceStore.defaultFileURL())

    private static let logger = Logger(
        subsystem: WorkspaceBundle.id,
        category: "workspace")

    /// Every context in rail order: loose ones first, then each folder's in folder order.
    @Published private(set) var contexts: [WorkspaceContext] = []

    /// The rail's folders, in rail order.
    @Published private(set) var groups: [WorkspaceGroup] = []

    private let fileURL: URL
    private let fileManager: FileManager
    private let homeFolder: URL

    init(
        fileURL: URL,
        fileManager: FileManager = .default,
        homeFolder: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.fileURL = fileURL
        self.fileManager = fileManager
        self.homeFolder = homeFolder.standardizedFileURL
        load()
    }

    /// Adds an empty context at the end of the list.
    @discardableResult
    func create() -> WorkspaceContext {
        let context = WorkspaceContext()
        contexts.append(context)
        arrange()
        return context
    }

    func context(id: WorkspaceContext.ID?) -> WorkspaceContext? {
        guard let id else { return nil }
        return contexts.first { $0.id == id }
    }

    /// Called when the context's terminal changes folder. Inside a repository the context
    /// maps to the repository root. Outside one, an unmapped context maps to the folder
    /// itself, except the home folder; a mapped context keeps its folder.
    /// Several contexts may share a folder, as several windows on one project would.
    @discardableResult
    func noteWorkingDirectory(_ url: URL, for id: WorkspaceContext.ID) -> MapResult {
        guard let index = contexts.firstIndex(where: { $0.id == id }) else { return .unchanged }
        let url = url.standardizedFileURL

        let target: URL
        if let root = WorkspaceContext.projectRoot(for: url, fileManager: fileManager) {
            target = root
        } else if contexts[index].folder == nil, url.path != homeFolder.path {
            target = url
        } else {
            return .unchanged
        }

        guard contexts[index].folder != target else { return .unchanged }
        contexts[index].folder = target
        contexts[index].redetect(fileManager: fileManager)
        save()
        return .mapped
    }

    /// Whether the terminal of `id` shows how to start a project: only while that
    /// workspace has no folder and no workspace in the rail has one yet, which is a fresh
    /// install until the first `cd` into a project.
    func showsFirstRunHint(for id: WorkspaceContext.ID?) -> Bool {
        guard let context = context(id: id), context.folder == nil else { return false }
        return contexts.allSatisfy { $0.folder == nil }
    }

    enum MapResult: Equatable {
        case unchanged
        case mapped
    }

    /// The workspace that comes on screen when `id` closes: the one below it in the rail,
    /// or the one above when it was last. Nil when it was the only one.
    static func neighbor(of id: WorkspaceContext.ID, in order: [WorkspaceContext.ID]) -> WorkspaceContext.ID? {
        guard let index = order.firstIndex(of: id) else { return order.first }
        if index + 1 < order.count { return order[index + 1] }
        return index > 0 ? order[index - 1] : nil
    }

    /// The name the rail shows. Contexts that share a name are numbered in rail order:
    /// "Fasted", "Fasted 2".
    func displayName(of context: WorkspaceContext) -> String {
        let same = contexts.filter { $0.name == context.name }
        guard same.count > 1, let index = same.firstIndex(where: { $0.id == context.id }), index > 0 else {
            return context.name
        }
        return "\(context.name) \(index + 1)"
    }

    /// Moves contexts in the rail, with the offsets a list's drag reports.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let valid = source.filter { contexts.indices.contains($0) }
        guard !valid.isEmpty else { return }
        let moving = valid.map { contexts[$0] }
        var rest = contexts
        for index in valid.reversed() { rest.remove(at: index) }
        let target = destination - valid.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(max(target, 0), rest.count))
        guard rest != contexts else { return }
        contexts = rest
        arrange()
        save()
    }

    // MARK: Folders

    func group(id: WorkspaceGroup.ID?) -> WorkspaceGroup? {
        guard let id else { return nil }
        return groups.first { $0.id == id }
    }

    /// The rail's lines top to bottom. A collapsed folder's workspaces are left out.
    var rows: [WorkspaceRailRow] {
        var rows = contexts.filter { $0.groupID == nil }.map { WorkspaceRailRow.workspace($0.id, grouped: false) }
        for group in groups {
            rows.append(.group(group.id))
            guard !group.collapsed else { continue }
            rows += contexts.filter { $0.groupID == group.id }.map { .workspace($0.id, grouped: true) }
        }
        return rows
    }

    func members(of id: WorkspaceGroup.ID) -> [WorkspaceContext.ID] {
        contexts.filter { $0.groupID == id }.map(\.id)
    }

    /// Adds a folder at the end of the rail, holding `context` when one is given.
    @discardableResult
    func createGroup(containing context: WorkspaceContext.ID? = nil) -> WorkspaceGroup {
        let group = WorkspaceGroup()
        groups.append(group)
        if let context, let index = contexts.firstIndex(where: { $0.id == context }) {
            contexts[index].groupID = group.id
            arrange()
        }
        save()
        return group
    }

    /// An empty name keeps the folder's current one.
    func renameGroup(id: WorkspaceGroup.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = groups.firstIndex(where: { $0.id == id }),
              groups[index].name != trimmed else { return }
        groups[index].name = trimmed
        save()
    }

    func setCollapsed(_ collapsed: Bool, group id: WorkspaceGroup.ID) {
        guard let index = groups.firstIndex(where: { $0.id == id }),
              groups[index].collapsed != collapsed else { return }
        groups[index].collapsed = collapsed
        save()
    }

    /// Opens the folder holding a context, so the selected workspace is always in view.
    func reveal(_ context: WorkspaceContext.ID) {
        guard let group = self.context(id: context)?.groupID else { return }
        setCollapsed(false, group: group)
    }

    /// Deletes the folder. Its workspaces stay open and move to the end of the loose ones.
    func removeGroup(id: WorkspaceGroup.ID) {
        guard groups.contains(where: { $0.id == id }) else { return }
        groups.removeAll { $0.id == id }
        arrange()
        save()
    }

    /// Moves a context to the end of a folder, or out of folders when `group` is nil.
    func setGroup(_ group: WorkspaceGroup.ID?, for context: WorkspaceContext.ID) {
        guard let index = contexts.firstIndex(where: { $0.id == context }),
              contexts[index].groupID != group,
              group == nil || groups.contains(where: { $0.id == group }) else { return }
        var moved = contexts.remove(at: index)
        moved.groupID = group
        contexts.append(moved)
        arrange()
        save()
    }

    /// Drops a dragged workspace so it lands on `row` of `rows`. It joins the folder whose
    /// line is above it, or none when it lands among the loose workspaces at the top.
    /// Dropped just under a collapsed folder, it goes to the end of that folder.
    func moveWorkspace(_ id: WorkspaceContext.ID, toRow row: Int) {
        var lines = rows
        guard let source = lines.firstIndex(where: { $0.id == id }) else { return }
        let line = lines.remove(at: source)
        let target = min(max(row, 0), lines.count)
        lines.insert(line, at: target)

        var group: WorkspaceGroup.ID?
        for above in lines[..<target].reversed() {
            if case .group(let groupID) = above { group = groupID; break }
        }

        guard var moved = context(id: id) else { return }
        moved.groupID = group
        var order: [WorkspaceContext] = []
        for line in lines {
            switch line {
            case .workspace(let contextID, _):
                if contextID == id {
                    order.append(moved)
                } else if let context = context(id: contextID) {
                    order.append(context)
                }
            case .group(let groupID):
                // A collapsed folder's workspaces have no lines; they keep their place.
                if self.group(id: groupID)?.collapsed == true {
                    order += contexts.filter { $0.groupID == groupID && $0.id != id }
                }
            }
        }
        guard order != contexts else { return }
        contexts = order
        arrange()
        save()
    }

    /// Keeps `contexts` in rail order, and loose any context whose folder is gone.
    private func arrange() {
        let known = Set(groups.map(\.id))
        var all = contexts
        for index in all.indices where all[index].groupID.map({ !known.contains($0) }) ?? false {
            all[index].groupID = nil
        }
        var ordered = all.filter { $0.groupID == nil }
        for group in groups {
            ordered += all.filter { $0.groupID == group.id }
        }
        if ordered != contexts { contexts = ordered }
    }

    /// Moves a folder, with its workspaces, to `index` among the folders.
    func moveGroup(_ id: WorkspaceGroup.ID, to index: Int) {
        guard let source = groups.firstIndex(where: { $0.id == id }) else { return }
        var order = groups
        let group = order.remove(at: source)
        order.insert(group, at: min(max(index, 0), order.count))
        guard order != groups else { return }
        groups = order
        arrange()
        save()
    }

    /// The place among the folders a dragged folder would land on. `blocks` holds each
    /// folder's first row and row count in rail order; the dragged one passes the others
    /// once its middle crosses theirs.
    static func folderDropIndex(
        blocks: [(start: Int, count: Int)], source: Int, translation: CGFloat, rowHeight: CGFloat
    ) -> Int {
        guard blocks.indices.contains(source), rowHeight > 0 else { return source }
        func middle(_ block: (start: Int, count: Int)) -> CGFloat {
            CGFloat(block.start) + CGFloat(block.count) / 2
        }
        let moving = middle(blocks[source]) + translation / rowHeight
        return blocks.indices.filter { $0 != source && middle(blocks[$0]) < moving }.count
    }

    /// The index a dragged rail row would land on, from how far the pointer has moved.
    /// Rows share one height, so the distance in rows is the whole answer.
    static func dropIndex(from source: Int, translation: CGFloat, rowHeight: CGFloat, count: Int) -> Int {
        guard count > 0, rowHeight > 0 else { return source }
        let rows = Int((translation / rowHeight).rounded())
        return min(max(source + rows, 0), count - 1)
    }

    /// Sets a custom name. An empty name returns the context to following its folder.
    func rename(id: WorkspaceContext.ID, to name: String) {
        guard let index = contexts.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        contexts[index].customName = trimmed.isEmpty ? nil : trimmed
        save()
    }

    /// Remembers the page the context's workbench last showed.
    func setPreviewURL(_ url: URL, for id: WorkspaceContext.ID) {
        guard let index = contexts.firstIndex(where: { $0.id == id }),
              contexts[index].previewURL != url else { return }
        contexts[index].previewURL = url
        save()
    }

    /// Remembers the simulator the user picked for the context's workbench.
    func setSimulatorName(_ name: String, for id: WorkspaceContext.ID) {
        guard let index = contexts.firstIndex(where: { $0.id == id }),
              contexts[index].simulatorName != name else { return }
        contexts[index].simulatorName = name
        save()
    }

    /// Remembers the scheme the user picked for the context's Run button.
    /// Sets or clears the icon the user picked. An image it replaces is deleted.
    func setIcon(_ icon: WorkspaceIcon?, for id: WorkspaceContext.ID) {
        guard let index = contexts.firstIndex(where: { $0.id == id }),
              contexts[index].icon != icon else { return }
        if let old = contexts[index].icon?.imageName, old != icon?.imageName {
            try? fileManager.removeItem(at: iconsFolder.appendingPathComponent(old))
        }
        contexts[index].icon = icon
        save()
    }

    /// Images picked as workspace icons, copied here so moving the original keeps them.
    var iconsFolder: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("icons", isDirectory: true)
    }

    func setSchemeName(_ name: String, for id: WorkspaceContext.ID) {
        guard let index = contexts.firstIndex(where: { $0.id == id }),
              contexts[index].schemeName != name else { return }
        contexts[index].schemeName = name
        save()
    }

    func remove(id: WorkspaceContext.ID) {
        if let image = context(id: id)?.icon?.imageName {
            try? fileManager.removeItem(at: iconsFolder.appendingPathComponent(image))
        }
        contexts.removeAll { $0.id == id }
        save()
    }

    // MARK: Persistence

    private struct File: Codable {
        var version: Int
        var contexts: [WorkspaceContext]
        /// Rail folders, added 2026-12-20. Older builds ignore them.
        var groups: [WorkspaceGroup]

        init(version: Int, contexts: [WorkspaceContext], groups: [WorkspaceGroup]) {
            self.version = version
            self.contexts = contexts
            self.groups = groups
        }

        /// One entry that can't be read is skipped; the rest of the rail still loads.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = (try? container.decode(Int.self, forKey: .version)) ?? 0
            contexts = try container.decode([WorkspaceLossy<WorkspaceContext>].self, forKey: .contexts)
                .compactMap(\.value)
            groups = ((try? container.decodeIfPresent([WorkspaceLossy<WorkspaceGroup>].self, forKey: .groups)) ?? nil)?
                .compactMap(\.value) ?? []
        }
    }

    /// Where a file that couldn't be read is kept, so the next save doesn't erase it.
    static func unreadableCopyURL(for fileURL: URL) -> URL {
        fileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let file = try JSONDecoder().decode(File.self, from: data)
            groups = file.groups
            contexts = file.contexts.filter { $0.folder != nil }
            arrange()
            redetect()
        } catch {
            Self.logger.error("could not read contexts: \(error.localizedDescription, privacy: .public)")
            let copy = Self.unreadableCopyURL(for: fileURL)
            try? fileManager.removeItem(at: copy)
            try? fileManager.copyItem(at: fileURL, to: copy)
        }
    }

    /// Looks at each folder again, since a project gains an Xcode project or a
    /// `package.json` over time and detection learns new layouts between versions. A
    /// folder that is missing, as on an unmounted disk, keeps what was saved.
    private func redetect() {
        var changed = false
        for index in contexts.indices {
            guard let folder = contexts[index].folder, fileManager.fileExists(atPath: folder.path) else { continue }
            if contexts[index].redetect(fileManager: fileManager) { changed = true }
        }
        if changed { save() }
    }

    private func save() {
        do {
            try fileManager.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let saved = contexts.filter { $0.folder != nil }
            try encoder.encode(File(version: 3, contexts: saved, groups: groups)).write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error("could not save contexts: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func defaultFileURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let bundleID = WorkspaceBundle.id
        return support
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("workspace.json")
    }
}

/// Decodes a value if it can and holds nil if it can't, so one bad entry in a saved list
/// doesn't fail the whole file.
struct WorkspaceLossy<Value: Decodable>: Decodable {
    var value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}
