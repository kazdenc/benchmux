import Darwin
import Foundation

/// A coding agent a pane was running when the window was saved, so the pane can reopen
/// the same conversation.
struct WorkspacePaneAgent: Codable, Equatable {
    enum Tool: String, Codable {
        case claude
        case codex
    }

    /// The pane's surface ID, which survives a relaunch.
    var pane: UUID
    var tool: Tool
    /// The conversation's ID, when it could be found.
    var session: String?

    /// What the restored shell runs. Without an ID it reopens the folder's latest conversation.
    var resumeCommand: String {
        let id = session.flatMap(Self.safeID)
        switch tool {
        case .claude: return id.map { "claude --resume \($0)" } ?? "claude --continue"
        case .codex: return id.map { "codex resume \($0)" } ?? "codex resume --last"
        }
    }

    /// An ID is typed into a shell, so it may hold only letters, digits, "-" and "_".
    static func safeID(_ id: String) -> String? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !id.isEmpty, id.count <= 64, id.unicodeScalars.allSatisfy(allowed.contains),
              id.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        return id
    }
}

extension CodingUserInfoKey {
    /// `[UUID: String]`: text a decoded surface types into its new shell, by surface ID.
    static let workspaceInitialInput = CodingUserInfoKey(rawValue: "workspaceInitialInput")!
}

/// Remembers which agent each pane's foreground process is, so the two-second scan asks
/// the system only when a pane's process changed or its answer has aged out.
struct WorkspaceAgentCache {
    /// How long an answer stands. A shell can turn into an agent without changing its
    /// process ID, and an agent can start a new conversation without restarting, so no
    /// answer is kept for good.
    static let maxAge: TimeInterval = 30

    /// Seconds between scans. A window nobody is looking at can wait.
    static func scanInterval(appActive: Bool) -> TimeInterval {
        appActive ? 2 : 10
    }

    private struct Entry {
        var pid: Int
        var agent: WorkspacePaneAgent?
        var read: Date
    }

    private var entries: [UUID: Entry] = [:]

    /// The agent in a pane, from memory when the same process was asked about lately.
    mutating func agent(
        pane: UUID,
        pid: Int,
        now: Date = Date(),
        lookup: (Int, UUID) -> WorkspacePaneAgent? = { WorkspaceAgents.agent(forForeground: $0, pane: $1) }
    ) -> WorkspacePaneAgent? {
        if let entry = entries[pane], entry.pid == pid, now.timeIntervalSince(entry.read) < Self.maxAge {
            return entry.agent
        }
        let agent = lookup(pid, pane)
        entries[pane] = Entry(pid: pid, agent: agent, read: now)
        return agent
    }

    /// Forgets panes that closed or went back to their shell prompt.
    mutating func prune(keeping panes: Set<UUID>) {
        entries = entries.filter { panes.contains($0.key) }
    }

    var count: Int { entries.count }

    /// The agents found, by pane.
    var agents: [UUID: WorkspacePaneAgent] { entries.compactMapValues(\.agent) }
}

/// Works out which agent, and which of its conversations, a pane's foreground process is.
enum WorkspaceAgents {
    /// Where the system is asked about processes, off the main thread.
    static let lookupQueue = DispatchQueue(label: "workspace.agents", qos: .utility)

    // MARK: Reading what the tools leave behind

    /// The tool a command line starts. Claude Code runs as `claude`; Codex runs as
    /// `node …/bin/codex`, or as `codex` when installed as a binary.
    static func tool(forArguments arguments: [String]) -> WorkspacePaneAgent.Tool? {
        for argument in arguments.prefix(2) {
            let name = ((argument as NSString).lastPathComponent as NSString).deletingPathExtension
            if let tool = WorkspacePaneAgent.Tool(rawValue: name) { return tool }
        }
        return nil
    }

    /// The session in Claude Code's record of a running process, `~/.claude/sessions/<pid>.json`.
    /// The record must be for this process: process IDs are reused.
    static func claudeSession(fromRecord data: Data, pid: Int) -> String? {
        struct Record: Decodable {
            var pid: Int
            var sessionId: String
        }
        guard let record = try? JSONDecoder().decode(Record.self, from: data), record.pid == pid else { return nil }
        return WorkspacePaneAgent.safeID(record.sessionId)
    }

    /// The session whose log Codex has open: `~/.codex/sessions/2026/12/16/rollout-<time>-<uuid>.jsonl`.
    static func codexSession(fromOpenFiles paths: [String]) -> String? {
        for path in paths where path.contains("/.codex/sessions/") {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            guard name.hasPrefix("rollout-"), name.count > 36 else { continue }
            let id = String(name.suffix(36))
            if UUID(uuidString: id) != nil { return id }
        }
        return nil
    }

    /// The session named on the command line by `codex resume <uuid>`.
    static func codexSession(fromArguments arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "resume"), arguments.indices.contains(index + 1),
              UUID(uuidString: arguments[index + 1]) != nil else { return nil }
        return arguments[index + 1]
    }

    // MARK: Asking the system

    /// The agent running in a pane, from the process in the foreground of its terminal.
    /// An agent's helper can be in front for a moment, so its parents are looked at too.
    static func agent(
        forForeground pid: Int,
        pane: UUID,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> WorkspacePaneAgent? {
        var current = Int32(truncatingIfNeeded: pid)
        for _ in 0..<4 {
            guard current > 1 else { return nil }
            let arguments = Self.arguments(of: current)
            switch tool(forArguments: arguments) {
            case .claude:
                let record = home.appendingPathComponent(".claude/sessions/\(current).json")
                let session = (try? Data(contentsOf: record)).flatMap { claudeSession(fromRecord: $0, pid: Int(current)) }
                return WorkspacePaneAgent(pane: pane, tool: .claude, session: session)
            case .codex:
                // The launcher starts the real Codex as a child, which holds the log.
                let family = [current] + children(of: current)
                let session = codexSession(fromOpenFiles: family.flatMap(openFiles(of:)))
                    ?? codexSession(fromArguments: arguments)
                return WorkspacePaneAgent(pane: pane, tool: .codex, session: session)
            case nil:
                current = parent(of: current)
            }
        }
        return nil
    }

    /// A process's command line, from the kernel.
    static func arguments(of pid: Int32) -> [String] {
        var name: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0 else { return [] }

        // The block is: argument count, the executable's path, padding, then the arguments.
        let count = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }

        var result: [String] = []
        while index < size, result.count < Int(count) {
            var end = index
            while end < size, buffer[end] != 0 { end += 1 }
            result.append(String(decoding: buffer[index..<end], as: UTF8.self))
            index = end + 1
        }
        return result
    }

    static func parent(of pid: Int32) -> Int32 {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return Int32(info.pbi_ppid)
    }

    static func children(of pid: Int32) -> [Int32] {
        var pids = [Int32](repeating: 0, count: 64)
        let count = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<Int32>.size))
        guard count > 0 else { return [] }
        return Array(pids.prefix(Int(count))).filter { $0 > 0 }
    }

    /// Paths of the files a process has open.
    static func openFiles(of pid: Int32) -> [String] {
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, needed)
        guard used > 0 else { return [] }

        var paths: [String] = []
        for descriptor in descriptors.prefix(Int(used) / stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else {
                continue
            }
            let path = withUnsafePointer(to: &info.pvip.vip_path) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            if !path.isEmpty { paths.append(path) }
        }
        return paths
    }
}
