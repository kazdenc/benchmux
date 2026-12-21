import Foundation
import Testing
@testable import Ghostty

struct WorkspaceAgentsTests {
    private let pane = UUID()

    @Test func resumeCommandUsesTheSessionOrTheLatest() {
        #expect(WorkspacePaneAgent(pane: pane, tool: .claude, session: "7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7")
            .resumeCommand == "claude --resume 7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7")
        #expect(WorkspacePaneAgent(pane: pane, tool: .claude, session: nil).resumeCommand == "claude --continue")
        #expect(WorkspacePaneAgent(pane: pane, tool: .codex, session: "01a27163-1356-7c81-8c75-0dc00437feeb")
            .resumeCommand == "codex resume 01a27163-1356-7c81-8c75-0dc00437feeb")
        #expect(WorkspacePaneAgent(pane: pane, tool: .codex, session: nil).resumeCommand == "codex resume --last")
    }

    @Test func anIDThatCouldRunShellCodeIsNotTyped() {
        #expect(WorkspacePaneAgent.safeID("abc; rm -rf ~") == nil)
        #expect(WorkspacePaneAgent.safeID("$(whoami)") == nil)
        #expect(WorkspacePaneAgent.safeID("") == nil)
        #expect(WorkspacePaneAgent.safeID("my_session-2") == "my_session-2")
        #expect(WorkspacePaneAgent(pane: pane, tool: .claude, session: "x`id`").resumeCommand == "claude --continue")
    }

    @Test func toolComesFromTheCommandLine() {
        #expect(WorkspaceAgents.tool(forArguments: ["claude", "--model", "opus"]) == .claude)
        #expect(WorkspaceAgents.tool(forArguments: ["/Users/me/.local/bin/claude"]) == .claude)
        #expect(WorkspaceAgents.tool(forArguments: ["node", "/Users/me/.npm-global/bin/codex", "resume"]) == .codex)
        #expect(WorkspaceAgents.tool(forArguments: ["node", "/x/lib/node_modules/@openai/codex/bin/codex.js"]) == .codex)
        #expect(WorkspaceAgents.tool(forArguments: ["/opt/bin/codex"]) == .codex)
        #expect(WorkspaceAgents.tool(forArguments: ["-zsh"]) == nil)
        // A file named like a tool, opened by something else, is not the tool.
        #expect(WorkspaceAgents.tool(forArguments: ["vim", "notes", "claude"]) == nil)
        #expect(WorkspaceAgents.tool(forArguments: []) == nil)
    }

    @Test func claudeRecordMustBelongToTheProcess() {
        let record = Data(#"{"pid":96897,"sessionId":"7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7","cwd":"/p","kind":"interactive","status":"shell"}"#.utf8)
        #expect(WorkspaceAgents.claudeSession(fromRecord: record, pid: 96897) == "7c3a1c1f-f55f-4eb7-a97b-5800d91f53f7")
        #expect(WorkspaceAgents.claudeSession(fromRecord: record, pid: 1234) == nil)
        #expect(WorkspaceAgents.claudeSession(fromRecord: Data("{}".utf8), pid: 96897) == nil)
    }

    @Test func codexSessionComesFromItsOpenLogOrItsArguments() {
        let id = "01a28025-364c-7780-848b-ae5afb29ac31"
        #expect(WorkspaceAgents.codexSession(fromOpenFiles: [
            "/dev/ttys004",
            "/Users/me/.codex/logs_2.sqlite",
            "/Users/me/.codex/sessions/2026/12/16/rollout-2026-12-16T13-37-32-\(id).jsonl",
        ]) == id)
        #expect(WorkspaceAgents.codexSession(fromOpenFiles: ["/Users/me/notes/rollout-x-\(id).jsonl"]) == nil)
        #expect(WorkspaceAgents.codexSession(fromOpenFiles: ["/Users/me/.codex/sessions/2026/12/16/rollout-short.jsonl"]) == nil)
        #expect(WorkspaceAgents.codexSession(fromArguments: ["node", "codex", "resume", id]) == id)
        #expect(WorkspaceAgents.codexSession(fromArguments: ["node", "codex", "resume", "--last"]) == nil)
        #expect(WorkspaceAgents.codexSession(fromArguments: ["node", "codex"]) == nil)
    }

    /// The system calls, tried on this test process.
    @Test func readsThisProcess() throws {
        let pid = getpid()
        #expect(!WorkspaceAgents.arguments(of: pid).isEmpty)
        #expect(WorkspaceAgents.parent(of: pid) == getppid())

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("workspace-open-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        #expect(WorkspaceAgents.openFiles(of: pid).contains { $0.hasSuffix(url.lastPathComponent) })

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["5"]
        try child.run()
        defer { child.terminate() }
        #expect(WorkspaceAgents.children(of: pid).contains(child.processIdentifier))
        #expect(WorkspaceAgents.arguments(of: child.processIdentifier) == ["/bin/sleep", "5"])
        #expect(WorkspaceAgents.agent(forForeground: Int(child.processIdentifier), pane: pane) == nil)
    }

    @Test func launchingSessionsVariablesAreDroppedAndSettingsKept() {
        let names = [
            "PATH", "HOME", "CLAUDECODE", "AI_AGENT", "CLAUDE_PID",
            "CLAUDE_CODE_CHILD_SESSION", "CLAUDE_CODE_SESSION_ID", "CLAUDE_CODE_ENTRYPOINT",
            "CLAUDE_CODE_MESSAGING_SOCKET", "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_MAX_OUTPUT_TOKENS",
            "CLAUDE_CONFIG_DIR", "ANTHROPIC_API_KEY",
        ]
        #expect(WorkspaceEnvironment.inheritedSessionVariables(in: names) == [
            "AI_AGENT", "CLAUDECODE", "CLAUDE_CODE_CHILD_SESSION", "CLAUDE_CODE_ENTRYPOINT",
            "CLAUDE_CODE_MESSAGING_SOCKET", "CLAUDE_CODE_SESSION_ID", "CLAUDE_PID",
        ])
    }
}
