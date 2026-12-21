import AppKit

/// One Ghostty theme file, reduced to the colors the settings window draws.
struct ThemeInfo: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let isCustom: Bool
    let url: URL
    let background: NSColor
    let foreground: NSColor
    /// Palette colors 0 to 15. Missing entries fall back to the foreground.
    let palette: [NSColor]

    /// True for themes with a light background, by relative luminance.
    var isLight: Bool { background.relativeLuminance > 0.5 }

    /// Reads a theme file. Returns nil when it sets no background, since such a file
    /// can't be previewed (and is usually not a theme).
    static func parse(name: String, text: String, url: URL, isCustom: Bool) -> ThemeInfo? {
        var background: NSColor?
        var foreground: NSColor?
        var palette: [Int: NSColor] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let key = SettingsOverrides.key(of: String(line)),
                  let equals = line.firstIndex(of: "=") else { continue }
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "background": background = NSColor(themeHex: value)
            case "foreground": foreground = NSColor(themeHex: value)
            case "palette":
                let parts = value.split(separator: "=", maxSplits: 1)
                if parts.count == 2, let index = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                   (0..<16).contains(index),
                   let color = NSColor(themeHex: parts[1].trimmingCharacters(in: .whitespaces)) {
                    palette[index] = color
                }
            default: break
            }
        }
        guard let background else { return nil }
        let fg = foreground ?? (background.relativeLuminance > 0.5 ? .black : .white)
        return ThemeInfo(
            name: name, isCustom: isCustom, url: url,
            background: background, foreground: fg,
            palette: (0..<16).map { palette[$0] ?? fg })
    }
}

/// Lists theme files the way Ghostty finds them: the user's themes folder first, then the
/// bundled ones. A user theme with a bundled theme's name replaces it.
enum ThemeCatalog {
    /// `$XDG_CONFIG_HOME/ghostty/themes`, else `~/.config/ghostty/themes`.
    static var userFolder: URL {
        let env = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        let base = env.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config", isDirectory: true)
        return base.appendingPathComponent("ghostty/themes", isDirectory: true)
    }

    static var bundledFolder: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("ghostty/themes", isDirectory: true)
    }

    static func load(userFolder: URL = userFolder, bundledFolder: URL? = bundledFolder) -> [ThemeInfo] {
        var byName: [String: ThemeInfo] = [:]
        for theme in themes(in: bundledFolder, isCustom: false) { byName[theme.name] = theme }
        for theme in themes(in: userFolder, isCustom: true) { byName[theme.name] = theme }
        return byName.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func themes(in folder: URL?, isCustom: Bool) -> [ThemeInfo] {
        guard let folder,
              let urls = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        else { return [] }
        return urls.compactMap { url in
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return ThemeInfo.parse(name: url.lastPathComponent, text: text, url: url, isCustom: isCustom)
        }
    }

    /// The short list the settings window opens on: the well-known families, dark first,
    /// each with its light partner where one exists. The other bundled themes stay one
    /// click (or a search) away.
    static let featuredNames: [String] = [
        "Ghostty Default Style Dark", "Apple System Colors", "Catppuccin Mocha", "Dracula", "Nord",
        "Gruvbox Dark", "TokyoNight", "Rose Pine", "Kanagawa Wave", "Everforest Dark Hard",
        "Monokai Pro", "Ayu Mirage", "Night Owl", "GitHub Dark Default", "Atom One Dark",
        "iTerm2 Solarized Dark", "Flexoki Dark", "Xcode Dark", "Vesper", "Poimandres",
        "Apple System Colors Light", "Catppuccin Latte", "Gruvbox Light", "TokyoNight Day",
        "Rose Pine Dawn", "Kanagawa Lotus", "Everforest Light Med", "GitHub Light Default",
        "Atom One Light", "iTerm2 Solarized Light", "Flexoki Light", "Xcode Light",
    ]

    /// The featured themes in `featuredNames` order, then the user's custom themes, then
    /// `selected` if it is none of those, so the theme in use always shows.
    static func featured(_ themes: [ThemeInfo], selected: String? = nil) -> [ThemeInfo] {
        let byName = Dictionary(themes.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        var result = featuredNames.compactMap { byName[$0] }
        var seen = Set(result.map(\.name))
        for theme in themes where theme.isCustom && seen.insert(theme.name).inserted {
            result.append(theme)
        }
        if let selected, !seen.contains(selected), let theme = byName[selected] {
            result.append(theme)
        }
        return result
    }

    /// The theme an arrow key moves to: `offset` places along `themes` (negative goes
    /// back), clamped to the ends. Nil when that lands on the current theme. With nothing
    /// selected (or the selection filtered out), it starts at the first theme going
    /// forward and the last going back.
    static func neighbor(of name: String?, in themes: [ThemeInfo], offset: Int) -> ThemeInfo? {
        guard !themes.isEmpty, offset != 0 else { return nil }
        guard let name, let index = themes.firstIndex(where: { $0.name == name }) else {
            return offset > 0 ? themes.first : themes.last
        }
        let next = min(max(index + offset, 0), themes.count - 1)
        return next == index ? nil : themes[next]
    }

    /// Themes whose name contains every word of `query`, ignoring case and accents.
    static func filter(_ themes: [ThemeInfo], query: String) -> [ThemeInfo] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return themes }
        return themes.filter { theme in
            words.allSatisfy { theme.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

/// Which appearance a theme applies to when the choice is split.
enum ThemeSlot: String, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: String { rawValue }
    var label: String { self == .light ? "Light" : "Dark" }
}

/// The `theme` config value: one theme, or a pair for light and dark appearance.
enum ThemeChoice: Equatable, Sendable {
    case single(String)
    case pair(light: String, dark: String)

    init?(configValue: String?) {
        guard let raw = configValue?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let value = Self.unquote(raw)
        var light: String?
        var dark: String?
        for part in value.split(separator: ",") {
            let piece = part.trimmingCharacters(in: .whitespaces)
            if piece.hasPrefix("light:") {
                light = String(piece.dropFirst("light:".count)).trimmingCharacters(in: .whitespaces)
            } else if piece.hasPrefix("dark:") {
                dark = String(piece.dropFirst("dark:".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        if let light, let dark {
            self = .pair(light: light, dark: dark)
        } else {
            self = .single(value)
        }
    }

    var configValue: String {
        switch self {
        case .single(let name): return name
        case .pair(let light, let dark): return "light:\(light),dark:\(dark)"
        }
    }

    var light: String {
        switch self {
        case .single(let name): return name
        case .pair(let light, _): return light
        }
    }

    var dark: String {
        switch self {
        case .single(let name): return name
        case .pair(_, let dark): return dark
        }
    }

    var isSplit: Bool {
        if case .pair = self { return true }
        return false
    }

    func name(for slot: ThemeSlot) -> String { slot == .light ? light : dark }

    /// Sets `name` on `slot` of a pair, or replaces a single theme.
    func applying(_ name: String, to slot: ThemeSlot) -> ThemeChoice {
        switch (self, slot) {
        case (.pair(_, let dark), .light): return .pair(light: name, dark: dark)
        case (.pair(let light, _), .dark): return .pair(light: light, dark: name)
        case (.single, _): return .single(name)
        }
    }

    /// Splits a single theme into a pair of the same theme, or joins a pair on `keep`'s
    /// theme. Nil when there's nothing to change.
    func split(_ split: Bool, keep: ThemeSlot) -> ThemeChoice? {
        switch (self, split) {
        case (.single(let name), true): return .pair(light: name, dark: name)
        case (.pair, false): return .single(name(for: keep))
        default: return nil
        }
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") else { return value }
        return String(value.dropFirst().dropLast())
    }
}

extension NSColor {
    /// Reads `#rrggbb`, `rrggbb` or `#rgb`, as Ghostty theme files write colors.
    convenience init?(themeHex: String) {
        var hex = themeHex.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1)
    }

    /// WCAG relative luminance, 0 for black to 1 for white.
    var relativeLuminance: CGFloat {
        guard let rgb = usingColorSpace(.sRGB) else { return 0 }
        func channel(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent)
            + 0.0722 * channel(rgb.blueComponent)
    }
}
