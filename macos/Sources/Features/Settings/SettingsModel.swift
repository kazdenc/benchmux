import Combine
import GhosttyKit
import SwiftUI

/// State behind the settings window. Writes Bench's overrides file and reloads the
/// config so every open terminal picks up the change.
@MainActor
final class SettingsModel: ObservableObject {
    let ghostty: Ghostty.App
    private let file: SettingsOverridesFile?
    @Published private(set) var overrides: SettingsOverrides
    /// Every theme Ghostty can load, sorted by name. Empty until the first scan finishes.
    @Published private(set) var themes: [ThemeInfo] = []
    private var configObserver: AnyCancellable?

    init(ghostty: Ghostty.App, file: SettingsOverridesFile? = SettingsOverridesFile.defaultURL.map(SettingsOverridesFile.init)) {
        self.ghostty = ghostty
        self.file = file
        self.overrides = file?.load() ?? SettingsOverrides()
        // Effective values come from the live config, so redraw whenever it reloads.
        configObserver = ghostty.$config.sink { [weak self] _ in self?.objectWillChange.send() }
        reloadThemes()
    }

    var config: Ghostty.Config { ghostty.config }

    /// True when Bench sets `key`, as opposed to the user's own config or the default.
    func isOverridden(_ key: String) -> Bool { overrides.value(for: key) != nil }

    /// Every key a control in the window writes.
    static let ownedKeys = [
        "theme", "font-family", "font-size", "adjust-cell-height",
        "background-opacity", "background-blur", "cursor-style", "cursor-style-blink",
    ]

    var hasOwnedOverrides: Bool { Self.ownedKeys.contains(where: isOverridden) }

    /// Removes every key the window writes, in one reload. Hand-added lines stay.
    func resetAll() {
        set(Dictionary(uniqueKeysWithValues: Self.ownedKeys.map { ($0, String?.none) }))
    }

    /// Writes `key` (nil removes it) and reloads the config.
    func set(_ key: String, _ value: String?) {
        set([key: value])
    }

    /// Writes several keys and reloads the config once.
    func set(_ values: [String: String?]) {
        // Re-read first so a hand edit made while the window was open survives.
        var next = file?.load() ?? overrides
        for (key, value) in values { next.set(key, value) }
        do {
            try file?.save(next)
        } catch {
            Ghostty.logger.warning("settings: could not save overrides: \(error.localizedDescription, privacy: .public)")
            return
        }
        overrides = next
        ghostty.reloadConfig()
    }

    // MARK: Values

    var fontSize: Double {
        get { Double(config.settingsFontSize) }
        set {
            let clamped = min(max(newValue, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
            set("font-size", Self.format(clamped))
        }
    }

    static let fontSizeRange: ClosedRange<Double> = 6...72

    /// Ghostty accepts decimals; whole numbers are written without a trailing ".0".
    nonisolated static func format(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%g", value)
    }

    /// The value in effect for `key` as written: Bench's, else the user's config.
    /// Values set inside `config-file` includes aren't seen.
    func writtenValue(_ key: String) -> String? {
        if let value = overrides.value(for: key) { return value }
        guard let text = try? String(contentsOfFile: userConfigPath, encoding: .utf8) else { return nil }
        return SettingsOverrides(text: text).value(for: key)
    }

    private var pendingWrites: [String: DispatchWorkItem] = [:]

    /// Like `set`, after a short pause, for sliders that change continuously.
    func setSoon(_ key: String, _ value: String?) {
        pendingWrites[key]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingWrites[key] = nil
            self?.set(key, value)
        }
        pendingWrites[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// Monospaced font families, loaded on first use.
    @Published private(set) var fontFamilies: [String] = []

    func loadFontFamilies() {
        guard fontFamilies.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            let families = SettingsValues.monospacedFamilies()
            await MainActor.run { [weak self] in self?.fontFamilies = families }
        }
    }

    // MARK: Theme

    /// Scans the theme folders off the main thread.
    func reloadThemes() {
        Task.detached(priority: .userInitiated) {
            let themes = ThemeCatalog.load()
            await MainActor.run { [weak self] in self?.themes = themes }
        }
    }

    /// The theme in effect: Bench's choice, else the user's config, else nil (Ghostty's
    /// built-in colors). A theme set inside a `config-file` include isn't seen here.
    var themeChoice: ThemeChoice? {
        if let value = overrides.value(for: "theme") { return ThemeChoice(configValue: value) }
        guard let text = try? String(contentsOfFile: userConfigPath, encoding: .utf8) else { return nil }
        return ThemeChoice(configValue: SettingsOverrides(text: text).value(for: "theme"))
    }

    /// Applies `name` to one appearance, or to both when the choice isn't split.
    func applyTheme(_ name: String, to slot: ThemeSlot) {
        set("theme", (themeChoice ?? .single(name)).applying(name, to: slot).configValue)
    }

    /// Splits the theme into a light and a dark one, or joins them on `keep`'s theme.
    func setThemeSplit(_ split: Bool, keep: ThemeSlot) {
        guard let next = (themeChoice ?? .single("")).split(split, keep: keep) else { return }
        // Splitting with no theme set yet starts both sides empty, which Ghostty rejects.
        if case .pair(let light, let dark) = next, light.isEmpty || dark.isEmpty { return }
        set("theme", next.configValue)
    }

    // MARK: Files

    var userConfigPath: String {
        Ghostty.AllocatedString(ghostty_config_open_path()).string
    }

    var overridesURL: URL? { file?.url }

    var overridesFileExists: Bool {
        guard let url = file?.url else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func openUserConfig() { ghostty.openConfig() }
}

extension ThemeSlot {
    /// The slot that matches the app's appearance right now.
    @MainActor static var current: ThemeSlot {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }
}

extension Ghostty.Config {
    /// The effective `font-size`, after Bench's overrides.
    var settingsFontSize: Float {
        guard let config else { return 13 }
        var v: Float = 13
        let key = "font-size"
        _ = ghostty_config_get(config, &v, key, UInt(key.lengthOfBytes(using: .utf8)))
        return v
    }
}
