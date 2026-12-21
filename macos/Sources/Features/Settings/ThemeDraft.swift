import AppKit

/// An editable theme file: the colors the editor shows, plus any other lines it keeps.
struct ThemeDraft: Equatable {
    /// The single-color keys the editor shows, in the order a saved file lists them.
    static let colorKeys = [
        "background", "foreground", "cursor-color", "cursor-text",
        "selection-background", "selection-foreground",
    ]

    /// Colors as `#rrggbb`, only for keys the file sets.
    private(set) var colors: [String: String] = [:]
    /// Palette colors 0 to 15 as `#rrggbb`, nil where the file sets none.
    private(set) var palette: [String?] = Array(repeating: nil, count: 16)
    /// Lines that are neither colors nor comments, kept as they are.
    private(set) var extraLines: [String] = []
    /// The theme this one started from, kept as a comment in the file.
    var basedOn: String?

    static let basedOnPrefix = "# Based on: "

    init(text: String, basedOn: String? = nil) {
        self.basedOn = basedOn
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(Self.basedOnPrefix) {
                self.basedOn = self.basedOn ?? String(line.dropFirst(Self.basedOnPrefix.count))
                continue
            }
            guard let key = SettingsOverrides.key(of: line), let equals = line.firstIndex(of: "=") else { continue }
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if Self.colorKeys.contains(key), let hex = NSColor(themeHex: value)?.themeHex {
                colors[key] = hex
            } else if key == "palette" {
                let parts = value.split(separator: "=", maxSplits: 1)
                if parts.count == 2, let index = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                   (0..<16).contains(index),
                   let hex = NSColor(themeHex: parts[1].trimmingCharacters(in: .whitespaces))?.themeHex {
                    palette[index] = hex
                }
            } else {
                extraLines.append(line)
            }
        }
        if colors["background"] == nil { colors["background"] = "#000000" }
        if colors["foreground"] == nil { colors["foreground"] = "#ffffff" }
    }

    /// The color shown for `key`, falling back the way Ghostty draws a missing one.
    func color(_ key: String) -> String {
        if let set = colors[key] { return set }
        switch key {
        case "cursor-color", "selection-background": return color("foreground")
        case "cursor-text", "selection-foreground": return color("background")
        default: return "#000000"
        }
    }

    func paletteColor(_ index: Int) -> String { palette[index] ?? color("foreground") }

    mutating func setColor(_ key: String, _ hex: String) { colors[key] = hex }
    mutating func setPalette(_ index: Int, _ hex: String) { palette[index] = hex }

    var text: String {
        var lines: [String] = []
        if let basedOn { lines.append(Self.basedOnPrefix + basedOn) }
        lines += extraLines
        for (index, hex) in palette.enumerated() {
            if let hex { lines.append("palette = \(index)=\(hex)") }
        }
        for key in Self.colorKeys {
            if let hex = colors[key] { lines.append("\(key) = \(hex)") }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Names

    /// Why `name` can't be used for a custom theme, or nil when it can. `editing` is the
    /// theme being renamed, which may keep its own name.
    static func nameProblem(_ name: String, themes: [ThemeInfo], editing: String?) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "Enter a name." }
        if trimmed.hasPrefix(".") || trimmed.contains(where: { "/,:".contains($0) }) {
            return "A name can't start with a dot or contain / , or :."
        }
        let lowered = trimmed.lowercased()
        if let editing, editing.lowercased() == lowered { return nil }
        guard let clash = themes.first(where: { $0.name.lowercased() == lowered }) else { return nil }
        return clash.isCustom ? "You already have a theme with this name." : "A built-in theme has this name."
    }

    /// "Base copy", then "Base copy 2" and up, skipping names already taken.
    static func copyName(of base: String, themes: [ThemeInfo]) -> String {
        let taken = Set(themes.map { $0.name.lowercased() })
        var candidate = "\(base) copy"
        var number = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(base) copy \(number)"
            number += 1
        }
        return candidate
    }
}

extension NSColor {
    /// `#rrggbb` in sRGB, as theme files write colors.
    var themeHex: String {
        let rgb = usingColorSpace(.sRGB) ?? self
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}
