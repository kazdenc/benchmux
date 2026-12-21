import Foundation

/// Bench's own config file: the keys the settings window owns, written in Ghostty's
/// `key = value` syntax and loaded after every other config file so its values win.
/// Lines Bench doesn't own (comments, keys added by hand) are kept as they are.
struct SettingsOverrides: Equatable {
    static let header = """
        # Written by Bench's settings window. Values here override your Ghostty config.
        # Edit with care: Bench rewrites the keys it owns.
        """

    private(set) var lines: [String]

    init(text: String = "") {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        self.lines = lines
    }

    var text: String {
        let body = lines.isEmpty ? [Self.header] : lines
        return body.joined(separator: "\n") + "\n"
    }

    /// The key a line sets, or nil for blanks and comments.
    static func key(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
              let equals = trimmed.firstIndex(of: "=") else { return nil }
        let key = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : key
    }

    /// The value of the last line that sets `key`, as Ghostty reads it.
    func value(for key: String) -> String? {
        guard let line = lines.last(where: { Self.key(of: $0) == key }),
              let equals = line.firstIndex(of: "=") else { return nil }
        return line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
    }

    /// Sets `key` to `value` in place of its first line, dropping any repeats. A nil value
    /// removes the key, so the user's own config applies again.
    mutating func set(_ key: String, _ value: String?) {
        let matches = lines.indices.filter { Self.key(of: lines[$0]) == key }
        guard let value else {
            for index in matches.reversed() { lines.remove(at: index) }
            return
        }
        let line = "\(key) = \(value)"
        guard let first = matches.first else {
            if lines.isEmpty { lines = Self.header.components(separatedBy: "\n") }
            lines.append(line)
            return
        }
        lines[first] = line
        for index in matches.dropFirst().reversed() { lines.remove(at: index) }
    }
}

/// Reads and writes `SettingsOverrides` at a file path.
struct SettingsOverridesFile {
    let url: URL

    /// `~/Library/Application Support/<bundle id>/settings.ghostty`. Debug builds have their
    /// own bundle ID, so they keep their own settings.
    static var defaultURL: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let bundle = WorkspaceBundle.id
        return support
            .appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent("settings.ghostty")
    }

    /// The path to hand Ghostty at load time, when the file exists.
    static var existingPath: String? {
        guard let url = defaultURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url.path
    }

    func load() -> SettingsOverrides {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return SettingsOverrides() }
        return SettingsOverrides(text: text)
    }

    func save(_ overrides: SettingsOverrides) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(overrides.text.utf8).write(to: url, options: .atomic)
    }
}
