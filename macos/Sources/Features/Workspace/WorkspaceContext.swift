import Foundation

/// A project the workspace can switch to. It starts empty and maps itself to a folder
/// when its terminal `cd`s into a project.
struct WorkspaceContext: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case web
        case xcode
        case other
    }

    var id: UUID

    /// The project root this context maps to. Nil until its terminal enters a project.
    var folder: URL?

    /// What the workbench shows first: the simulator when the project has an Xcode
    /// project, else the web preview. Kept in the file so an older build still reads it.
    var kind: Kind

    /// The project has an Xcode project or workspace, at its top or one folder down.
    var hasXcode: Bool

    /// The project has a `package.json` at its top.
    var hasWeb: Bool

    /// A name the user typed. When nil the name follows the folder.
    var customName: String?

    /// Page the web workbench opens. Set in phase 4.
    var previewURL: URL?

    /// Simulator the iOS workbench mirrors. Set in phase 6.
    var simulatorName: String?

    /// Scheme the iOS workbench builds and runs.
    var schemeName: String?

    /// The icon the user picked for the rail. Nil shows the project's own icon, else a
    /// letter tile.
    var icon: WorkspaceIcon?

    /// The rail folder holding this workspace. Nil leaves it loose at the top of the rail.
    var groupID: UUID?

    init(
        id: UUID = UUID(),
        folder: URL? = nil,
        kind: Kind = .other,
        customName: String? = nil,
        previewURL: URL? = nil,
        simulatorName: String? = nil,
        schemeName: String? = nil,
        icon: WorkspaceIcon? = nil,
        groupID: UUID? = nil
    ) {
        self.id = id
        self.folder = folder
        self.kind = kind
        self.hasXcode = kind == .xcode
        self.hasWeb = kind == .web
        self.customName = customName
        self.previewURL = previewURL
        self.simulatorName = simulatorName
        self.schemeName = schemeName
        self.icon = icon
        self.groupID = groupID
    }

    /// Reads a context saved by any version of the app. Only `id` is required: a field
    /// that is missing, or holds a value this version doesn't know, takes its default, so
    /// an update or a step back to an older build never empties the rail.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        folder = try? container.decodeIfPresent(URL.self, forKey: .folder)
        kind = (try? container.decodeIfPresent(String.self, forKey: .kind)).flatMap(Kind.init(rawValue:)) ?? .other
        // A file from before these two facts were saved has only the kind.
        hasXcode = (try? container.decodeIfPresent(Bool.self, forKey: .hasXcode)) ?? (kind == .xcode)
        hasWeb = (try? container.decodeIfPresent(Bool.self, forKey: .hasWeb)) ?? (kind == .web)
        customName = try? container.decodeIfPresent(String.self, forKey: .customName)
        previewURL = try? container.decodeIfPresent(URL.self, forKey: .previewURL)
        simulatorName = try? container.decodeIfPresent(String.self, forKey: .simulatorName)
        schemeName = try? container.decodeIfPresent(String.self, forKey: .schemeName)
        icon = try? container.decodeIfPresent(WorkspaceIcon.self, forKey: .icon)
        groupID = try? container.decodeIfPresent(UUID.self, forKey: .groupID)
    }

    /// What the workbench can show: the simulator for an Xcode project, a browser for a
    /// web project or anything that is neither. A project with both gets both, simulator first.
    var workbenchSides: [WorkbenchSide] {
        var sides: [WorkbenchSide] = []
        if hasXcode { sides.append(.simulator) }
        if hasWeb || !hasXcode { sides.append(.browser) }
        return sides
    }

    var name: String {
        customName ?? folder?.lastPathComponent ?? "New project"
    }

    /// The nearest folder at or above `url` that holds a `.git` entry, or nil when
    /// `url` is not inside a repository.
    static func projectRoot(for url: URL, fileManager: FileManager = .default) -> URL? {
        // Walk path components; `deletingLastPathComponent()` on "/" yields "/.." and
        // never reaches a fixed point.
        var components = url.standardizedFileURL.pathComponents
        while !components.isEmpty {
            let candidate = URL(fileURLWithPath: NSString.path(withComponents: components), isDirectory: true)
            if fileManager.fileExists(atPath: candidate.appendingPathComponent(".git").path) {
                return candidate.standardizedFileURL
            }
            components.removeLast()
        }
        return nil
    }

    /// What a project folder holds. An Xcode project, at the top or one folder down, wins
    /// over a `package.json` for the kind, so a native app with web tooling reads as Xcode.
    struct Detection: Equatable {
        var hasXcode: Bool
        var hasWeb: Bool

        var kind: Kind { hasXcode ? .xcode : hasWeb ? .web : .other }
    }

    static func detect(in folder: URL, fileManager: FileManager = .default) -> Detection {
        Detection(
            hasXcode: SimulatorDevices.xcodeDocument(in: folder, fileManager: fileManager) != nil,
            hasWeb: fileManager.fileExists(atPath: folder.appendingPathComponent("package.json").path))
    }

    static func detectKind(in folder: URL, fileManager: FileManager = .default) -> Kind {
        detect(in: folder, fileManager: fileManager).kind
    }

    /// Looks at the folder again. Returns whether anything changed.
    @discardableResult
    mutating func redetect(fileManager: FileManager = .default) -> Bool {
        guard let folder else { return false }
        let found = Self.detect(in: folder, fileManager: fileManager)
        guard found != Detection(hasXcode: hasXcode, hasWeb: hasWeb) || found.kind != kind else { return false }
        hasXcode = found.hasXcode
        hasWeb = found.hasWeb
        kind = found.kind
        return true
    }
}

/// One of the workbench's tabs.
enum WorkbenchSide: String, Codable, CaseIterable {
    case simulator
    case browser
}
