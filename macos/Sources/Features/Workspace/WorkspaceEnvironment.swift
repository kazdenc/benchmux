import Darwin
import Foundation

/// Keeps a launching agent's session out of the shells this app starts. Opened from inside
/// Claude Code, the app inherits that session's variables; an agent started in a pane then
/// takes itself for a child of it, saves no transcript and can't be resumed.
enum WorkspaceEnvironment {
    /// Variables an agent session sets for its own child processes.
    static let sessionVariables: Set<String> = [
        "AI_AGENT",
        "CLAUDECODE",
        "CLAUDE_EFFORT",
        "CLAUDE_PID",
        "CLAUDE_TMPDIR",
    ]

    /// `CLAUDE_CODE_` names that are settings a person exports, which stay.
    static let keptPrefixes = ["CLAUDE_CODE_USE_", "CLAUDE_CODE_MAX_", "CLAUDE_CODE_DISABLE_", "CLAUDE_CODE_ENABLE_"]

    /// The names to drop from an environment.
    static func inheritedSessionVariables(in names: some Sequence<String>) -> [String] {
        names.filter { name in
            if sessionVariables.contains(name) { return true }
            return name.hasPrefix("CLAUDE_CODE_") && !keptPrefixes.contains { name.hasPrefix($0) }
        }.sorted()
    }

    /// Drops them from this process, before any shell starts.
    static func scrub() {
        for name in inheritedSessionVariables(in: ProcessInfo.processInfo.environment.keys) {
            unsetenv(name)
        }
    }
}
