import Foundation

extension Notification.Name {
    /// Posted with the surface as object when it shows a desktop notification (OSC 9 or
    /// 777, or a finished command), whether or not macOS lets the notification through.
    static let workspaceSurfaceDidNotify = Notification.Name("\(WorkspaceBundle.releaseID).surfaceDidNotify")

    /// Posted with the surface as object when shell integration reports a finished command.
    /// `userInfo[exitCodeKey]` holds the exit code as an `Int`, -1 when none was reported.
    static let workspaceCommandDidFinish = Notification.Name("\(WorkspaceBundle.releaseID).commandDidFinish")
}

/// Holds the marks apart from the rest of the window's state. A mark changes every few
/// seconds while agents work; kept here, a change redraws the marks in the rail and on the
/// tabs and leaves the rest of the tab strip, the terminal and the workbench alone.
final class WorkspaceAttentionModel: ObservableObject {
    /// Marks keyed by context, for the rail.
    @Published var value = WorkspaceAttention()
    /// Marks keyed by terminal tab, for the tab strip.
    @Published var tabs = WorkspaceAttention()
}

/// What each context's row in the rail shows, one mark per row.
struct WorkspaceAttention: Equatable {
    static let exitCodeKey = "exitCode"

    /// The mark a row shows, strongest first. Only `waiting` asks for action.
    enum Mark: Equatable {
        /// An agent asked a question or for permission: the bell rang or a notification
        /// went up while another context was on screen.
        case waiting
        /// A command exited with an error while another context was on screen.
        case failed
        /// Marked unread from the rail's menu, to come back to.
        case unread
        /// A dev server is up on this port.
        case server(port: Int)
        /// An agent is working: its pane's text keeps changing.
        case working
        /// A command finished while another context was on screen.
        case finished
    }

    private(set) var waiting: Set<UUID> = []
    private(set) var failed: Set<UUID> = []
    private(set) var finished: Set<UUID> = []
    private(set) var unread: Set<UUID> = []

    /// Contexts with an agent pane whose text changed since the last look.
    var working: Set<UUID> = []

    /// The port of the dev server running in each context.
    var servers: [UUID: Int] = [:]

    /// The bell or a notification from a context. The context on screen is never marked:
    /// its own terminal already shows what happened.
    mutating func noteWaiting(_ context: UUID, active: UUID?) {
        guard context != active else { return }
        waiting.insert(context)
    }

    /// A finished command from a context. A failure replaces an earlier success, and a
    /// success leaves an earlier failure standing until the context is opened.
    mutating func noteFinished(_ context: UUID, exitCode: Int, active: UUID?) {
        guard context != active else { return }
        if exitCode > 0 {
            failed.insert(context)
            finished.remove(context)
        } else if !failed.contains(context) {
            finished.insert(context)
        }
    }

    /// Opening a context clears what happened there while it was away.
    mutating func open(_ context: UUID) {
        waiting.remove(context)
        failed.remove(context)
        finished.remove(context)
        unread.remove(context)
    }

    /// Marks a context to come back to. The context on screen keeps the mark until it is
    /// left and opened again.
    mutating func markUnread(_ context: UUID) {
        unread.insert(context)
    }

    /// Whether a context holds something not yet looked at, which opening it would clear.
    func isUnread(_ context: UUID) -> Bool {
        [waiting, failed, finished, unread].contains { $0.contains(context) }
    }

    mutating func forget(_ context: UUID) {
        open(context)
        working.remove(context)
        servers[context] = nil
    }

    func mark(for context: UUID) -> Mark? {
        if waiting.contains(context) { return .waiting }
        if failed.contains(context) { return .failed }
        if unread.contains(context) { return .unread }
        if let port = servers[context] { return .server(port: port) }
        if working.contains(context) { return .working }
        if finished.contains(context) { return .finished }
        return nil
    }
}
