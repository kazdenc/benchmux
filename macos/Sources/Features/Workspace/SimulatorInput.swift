import Foundation

/// Sends touches and keys to a simulator through `axe serve`, one long-lived process per
/// device that reads a command per line. Without `axe` installed the panel stays view only.
final class SimulatorInput {
    /// The simulator's screen in points, in its current orientation. Touch coordinates
    /// use these units.
    struct Screen: Equatable {
        var width: Double
        var height: Double
    }

    let udid: String
    private let process = Process()
    private let stdin = Pipe()
    private let stdout = Pipe()
    private var buffer = Data()
    private let queue = DispatchQueue(label: "workspace.simulator-input")

    /// Called on the main queue when the simulator reports its screen size.
    var onScreen: ((Screen) -> Void)?

    /// Starts `axe serve` for the device. Nil when `axe` is not installed or won't start.
    init?(udid: String, axe: URL? = SimulatorInput.findAxe()) {
        guard let axe else { return nil }
        self.udid = udid
        process.executableURL = axe
        process.arguments = ["serve", "--udid", udid]
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.queue.async { self?.consume(data) }
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        send(Self.displays)
    }

    deinit {
        stop()
    }

    var isRunning: Bool { process.isRunning }

    /// Closing standard input ends `axe serve`.
    func stop() {
        stdout.fileHandleForReading.readabilityHandler = nil
        try? stdin.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    func send(_ command: String) {
        guard process.isRunning else { return }
        queue.async { [stdin] in
            try? stdin.fileHandleForWriting.write(contentsOf: Data((command + "\n").utf8))
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let screen = Self.screen(fromReply: Data(line)) {
                DispatchQueue.main.async { [weak self] in self?.onScreen?(screen) }
            }
        }
    }

    // MARK: Commands

    static let displays = "displays"
    static let home = "button home"

    enum TouchPhase {
        case down
        case move
        case up
    }

    /// The one command for a finished gesture. Each command takes `axe` a few hundred
    /// milliseconds, so a gesture is sent whole when the finger lifts instead of as a
    /// stream of moves that would queue up. A short press that stays put is a tap, a long
    /// one a long press, and anything that travels is a swipe at the speed it was made.
    static func gesture(
        from start: (x: Double, y: Double),
        to end: (x: Double, y: Double),
        duration: TimeInterval
    ) -> String {
        let distance = ((end.x - start.x) * (end.x - start.x) + (end.y - start.y) * (end.y - start.y)).squareRoot()
        if distance < tapSlop {
            if duration < longPress {
                return "tap -x \(format(start.x)) -y \(format(start.y))"
            }
            let hold = String(format: "%.2f", min(duration, 10))
            return "touch -x \(format(start.x)) -y \(format(start.y)) --down --up --delay \(hold)"
        }
        let seconds = String(format: "%.2f", min(max(duration, 0.08), 1.5))
        return "swipe --start-x \(format(start.x)) --start-y \(format(start.y))"
            + " --end-x \(format(end.x)) --end-y \(format(end.y)) --duration \(seconds)"
    }

    /// How far, in screen points, a press may wander and still be a tap.
    static let tapSlop = 10.0
    /// How long, in seconds, a press is held before it is a long press.
    static let longPress = 0.45

    /// Types text on the simulator's keyboard. Returns nil for text with nothing to type.
    static func type(_ text: String) -> String? {
        let printable = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        guard !printable.isEmpty else { return nil }
        // Single quotes keep everything literal; a quote itself closes, escapes, reopens.
        let quoted = String(String.UnicodeScalarView(printable)).replacingOccurrences(of: "'", with: "'\\''")
        return "type '\(quoted)'"
    }

    /// The command for a Mac key that has no text: Return, Delete, Tab, Escape and the
    /// arrows, by macOS virtual key code. Nil for other keys.
    static func key(forMacKeyCode keyCode: UInt16) -> String? {
        let hid: Int
        switch keyCode {
        case 36, 76: hid = 40 // Return, Enter
        case 53: hid = 41 // Escape
        case 51: hid = 42 // Delete
        case 48: hid = 43 // Tab
        case 124: hid = 79 // Right
        case 123: hid = 80 // Left
        case 125: hid = 81 // Down
        case 126: hid = 82 // Up
        default: return nil
        }
        return "key \(hid)"
    }

    /// Where a point in the picture lands on the screen. `u` and `v` run 0 to 1 from the
    /// picture's top left as shown; points outside are pulled to the nearest edge.
    static func point(u: Double, v: Double, on screen: Screen) -> (x: Double, y: Double) {
        let x = min(max(u, 0), 1) * screen.width
        let y = min(max(v, 0), 1) * screen.height
        return (min(x, screen.width - 1), min(y, screen.height - 1))
    }

    /// Reads the screen size out of a `displays` reply line. Nil for other replies.
    static func screen(fromReply line: Data) -> Screen? {
        struct Reply: Decodable {
            struct Payload: Decodable {
                struct Result: Decodable {
                    struct Active: Decodable {
                        var width: Double
                        var height: Double
                    }
                    var activeScreen: Active
                }
                var result: Result
            }
            var command: String
            var data: Payload
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: line),
              reply.command == "displays" else { return nil }
        let active = reply.data.result.activeScreen
        guard active.width > 0, active.height > 0 else { return nil }
        return Screen(width: active.width, height: active.height)
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// Looks for `axe` where it is usually installed. The app's own PATH is the short
    /// system one, so the shell's PATH is no help here.
    static func findAxe(fileManager: FileManager = .default) -> URL? {
        let home = fileManager.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin/axe", "/opt/homebrew/bin/axe", "/usr/local/bin/axe"]
        return candidates
            .first { fileManager.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }
}
