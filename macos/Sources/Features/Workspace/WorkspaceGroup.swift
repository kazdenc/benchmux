import Foundation

/// A folder in the rail that holds workspaces. Called a group in code, since a
/// workspace's `folder` is already its project folder on disk.
struct WorkspaceGroup: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    /// Collapsed folders hide their workspaces and show their strongest mark instead.
    var collapsed: Bool

    static let defaultName = "New folder"

    init(id: UUID = UUID(), name: String = WorkspaceGroup.defaultName, collapsed: Bool = false) {
        self.id = id
        self.name = name
        self.collapsed = collapsed
    }

    /// Only `id` is required, as for contexts.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil
        self.name = name.flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultName
        collapsed = (try? container.decodeIfPresent(Bool.self, forKey: .collapsed)) ?? false
    }
}

/// One line of the rail, top to bottom: loose workspaces first, then each folder followed
/// by its workspaces unless it is collapsed.
enum WorkspaceRailRow: Equatable, Identifiable {
    case workspace(WorkspaceContext.ID, grouped: Bool)
    case group(WorkspaceGroup.ID)

    var id: UUID {
        switch self {
        case .workspace(let id, _): id
        case .group(let id): id
        }
    }
}

extension WorkspaceAttention {
    /// The strongest mark among several contexts, for a collapsed folder.
    func mark(forAny contexts: [UUID]) -> Mark? {
        let marks = contexts.compactMap { mark(for: $0) }
        func first(_ match: (Mark) -> Bool) -> Mark? { marks.first(where: match) }
        return first { $0 == .waiting }
            ?? first { $0 == .failed }
            ?? first { $0 == .unread }
            ?? first { if case .server = $0 { true } else { false } }
            ?? first { $0 == .working }
            ?? first { $0 == .finished }
    }
}
