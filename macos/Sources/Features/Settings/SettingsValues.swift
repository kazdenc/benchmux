import AppKit

/// `cursor-style` values, as Ghostty spells them.
enum CursorShape: String, CaseIterable, Identifiable {
    case block, bar, underline
    case hollowBlock = "block_hollow"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .block: "Block"
        case .bar: "Bar"
        case .underline: "Underline"
        case .hollowBlock: "Hollow block"
        }
    }

    init(configValue: String?) {
        self = configValue.flatMap { CursorShape(rawValue: $0.trimmingCharacters(in: .whitespaces)) } ?? .block
    }
}

/// `background-blur` choices the window offers. Glass needs macOS 26.
enum WindowBlur: String, CaseIterable, Identifiable {
    case off, blur, glass, clearGlass

    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .blur: "Blur"
        case .glass: "Glass"
        case .clearGlass: "Clear glass"
        }
    }

    var configValue: String {
        switch self {
        case .off: "false"
        case .blur: "true"
        case .glass: "macos-glass-regular"
        case .clearGlass: "macos-glass-clear"
        }
    }

    /// Reads a config value. Any blur radius above zero counts as blur.
    init(configValue: String?) {
        switch configValue?.trimmingCharacters(in: .whitespaces).lowercased() {
        case nil, "", "false", "0": self = .off
        case "macos-glass-regular": self = .glass
        case "macos-glass-clear": self = .clearGlass
        default: self = .blur
        }
    }

    static var available: [WindowBlur] {
        if #available(macOS 26.0, *) { return allCases }
        return [.off, .blur]
    }
}

enum SettingsValues {
    /// `adjust-cell-height` as a percentage; unset is 0. Pixel values and anything
    /// unreadable give nil, so the window leaves them alone.
    static func lineHeightPercent(_ value: String?) -> Int? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return 0 }
        guard value.hasSuffix("%") else { return nil }
        return Int(value.dropLast().trimmingCharacters(in: .whitespaces))
    }

    /// Zero clears the key so Ghostty's own spacing applies.
    static func lineHeightValue(_ percent: Int) -> String? {
        percent == 0 ? nil : "\(percent)%"
    }

    /// Two decimals at most, without trailing zeros: 0.85, 0.9, 1.
    static func opacityValue(_ opacity: Double) -> String {
        let clamped = min(max(opacity, 0), 1)
        let rounded = (clamped * 100).rounded() / 100
        return rounded == 1 ? "1" : String(format: "%g", rounded)
    }

    /// Ghostty booleans: `true` and `false`; anything else is unset.
    static func bool(_ value: String?) -> Bool? {
        switch value?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "true": true
        case "false": false
        default: nil
        }
    }

    /// The first `font-family` the config sets, unquoted. Empty means the built-in font.
    static func fontFamily(_ value: String?) -> String? {
        guard var value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") { value = String(value.dropFirst().dropLast()) }
        return value.isEmpty ? nil : value
    }

    /// Installed font families whose regular face is fixed-pitch, sorted by name.
    static func monospacedFamilies() -> [String] {
        let manager = NSFontManager.shared
        return manager.availableFontFamilies.filter { family in
            guard !family.hasPrefix("."),
                  let member = manager.availableMembers(ofFontFamily: family)?.first,
                  let name = member.first as? String,
                  let font = NSFont(name: name, size: 12) else { return false }
            return font.isFixedPitch || font.fontDescriptor.symbolicTraits.contains(.monoSpace)
        }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
