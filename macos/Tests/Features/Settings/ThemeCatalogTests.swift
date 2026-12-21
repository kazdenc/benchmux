import AppKit
import Foundation
import Testing
@testable import Ghostty

struct ThemeCatalogTests {
    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("theme-tests-\(UUID().uuidString)", isDirectory: true)
    }

    private func write(_ text: String, named name: String, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }

    private let mocha = """
        palette = 0=#45475a
        palette = 1=#f38ba8
        palette = 15=#a6adc8
        background = #1e1e2e
        foreground = #cdd6f4
        cursor-color = #f5e0dc
        """

    @Test func parsesColorsAndFillsMissingPalette() throws {
        let theme = try #require(ThemeInfo.parse(name: "Mocha", text: mocha, url: URL(fileURLWithPath: "/x"), isCustom: false))
        #expect(theme.background == NSColor(themeHex: "#1e1e2e"))
        #expect(theme.foreground == NSColor(themeHex: "cdd6f4"))
        #expect(theme.palette.count == 16)
        #expect(theme.palette[1] == NSColor(themeHex: "#f38ba8"))
        #expect(theme.palette[2] == theme.foreground)
        #expect(!theme.isLight)
    }

    @Test func fileWithoutBackgroundIsSkipped() {
        #expect(ThemeInfo.parse(name: "x", text: "foreground = #fff\n", url: URL(fileURLWithPath: "/x"), isCustom: false) == nil)
    }

    @Test func lightBackgroundReadsAsLight() throws {
        let theme = try #require(ThemeInfo.parse(name: "Paper", text: "background = #f8f8f2\n", url: URL(fileURLWithPath: "/x"), isCustom: false))
        #expect(theme.isLight)
        #expect(theme.foreground == .black)
    }

    @Test func hexForms() {
        #expect(NSColor(themeHex: "#fff") == NSColor(themeHex: "ffffff"))
        #expect(NSColor(themeHex: "#12345") == nil)
        #expect(NSColor(themeHex: "zzzzzz") == nil)
    }

    @Test func userThemesReplaceBundledAndSortByName() throws {
        let root = scratch()
        let bundled = root.appendingPathComponent("bundled")
        let user = root.appendingPathComponent("user")
        try write("background = #000000\n", named: "Zenburn", in: bundled)
        try write("background = #000000\n", named: "theme 10", in: bundled)
        try write("background = #000000\n", named: "theme 9", in: bundled)
        try write("background = #ffffff\n", named: "Zenburn", in: user)
        try write("not a theme\n", named: "README", in: user)

        let themes = ThemeCatalog.load(userFolder: user, bundledFolder: bundled)
        #expect(themes.map(\.name) == ["theme 9", "theme 10", "Zenburn"])
        #expect(themes.last?.isCustom == true)
        #expect(themes.last?.isLight == true)
        try? FileManager.default.removeItem(at: root)
    }

    @Test func missingFoldersAreEmpty() {
        #expect(ThemeCatalog.load(userFolder: scratch(), bundledFolder: nil).isEmpty)
    }

    @Test func searchMatchesEveryWordIgnoringCase() throws {
        let themes = ["Catppuccin Mocha", "Catppuccin Latte", "Dracula"].compactMap {
            ThemeInfo.parse(name: $0, text: "background = #000\n", url: URL(fileURLWithPath: "/x"), isCustom: false)
        }
        #expect(ThemeCatalog.filter(themes, query: "cat moch").map(\.name) == ["Catppuccin Mocha"])
        #expect(ThemeCatalog.filter(themes, query: "  ").count == 3)
        #expect(ThemeCatalog.filter(themes, query: "nord").isEmpty)
    }

    @Test(arguments: [
        ("Dracula", ThemeChoice.single("Dracula")),
        ("\"Builtin Dark\"", ThemeChoice.single("Builtin Dark")),
        ("light:Catppuccin Latte,dark:Catppuccin Mocha", ThemeChoice.pair(light: "Catppuccin Latte", dark: "Catppuccin Mocha")),
        ("dark: B , light: A", ThemeChoice.pair(light: "A", dark: "B")),
    ])
    func parsesThemeValue(value: String, expected: ThemeChoice) {
        #expect(ThemeChoice(configValue: value) == expected)
    }

    @Test func emptyThemeValueIsNil() {
        #expect(ThemeChoice(configValue: nil) == nil)
        #expect(ThemeChoice(configValue: "  ") == nil)
    }

    @Test func themeValueRoundTrips() {
        let pair = ThemeChoice.pair(light: "A", dark: "B")
        #expect(ThemeChoice(configValue: pair.configValue) == pair)
        #expect(pair.configValue == "light:A,dark:B")
    }

    @Test func applyingTargetsOneSideOfAPair() {
        let pair = ThemeChoice.pair(light: "A", dark: "B")
        #expect(pair.applying("C", to: .light) == .pair(light: "C", dark: "B"))
        #expect(pair.applying("C", to: .dark) == .pair(light: "A", dark: "C"))
        #expect(ThemeChoice.single("A").applying("C", to: .light) == .single("C"))
    }

    @Test func arrowKeysWalkTheVisibleList() {
        let themes = ["A", "B", "C"].compactMap {
            ThemeInfo.parse(name: $0, text: "background = #000\n", url: URL(fileURLWithPath: "/x"), isCustom: false)
        }
        #expect(ThemeCatalog.neighbor(of: "A", in: themes, offset: 1)?.name == "B")
        #expect(ThemeCatalog.neighbor(of: "B", in: themes, offset: -1)?.name == "A")
        #expect(ThemeCatalog.neighbor(of: "C", in: themes, offset: 1) == nil)
        #expect(ThemeCatalog.neighbor(of: "A", in: themes, offset: -1) == nil)
        #expect(ThemeCatalog.neighbor(of: nil, in: themes, offset: 1)?.name == "A")
        #expect(ThemeCatalog.neighbor(of: "Filtered out", in: themes, offset: -1)?.name == "C")
        #expect(ThemeCatalog.neighbor(of: "A", in: [], offset: 1) == nil)
    }

    @Test func arrowKeysJumpARowInTheGrid() {
        let themes = ["A", "B", "C", "D"].compactMap {
            ThemeInfo.parse(name: $0, text: "background = #000\n", url: URL(fileURLWithPath: "/x"), isCustom: false)
        }
        #expect(ThemeCatalog.neighbor(of: "A", in: themes, offset: 3)?.name == "D")
        #expect(ThemeCatalog.neighbor(of: "C", in: themes, offset: 3)?.name == "D")
        #expect(ThemeCatalog.neighbor(of: "B", in: themes, offset: -3)?.name == "A")
    }

    @Test func featuredKeepsOrderAddsCustomAndSelection() {
        func theme(_ name: String, custom: Bool = false) -> ThemeInfo? {
            ThemeInfo.parse(name: name, text: "background = #000\n", url: URL(fileURLWithPath: "/x"), isCustom: custom)
        }
        let themes = [theme("Zenburn"), theme("Nord"), theme("Dracula"), theme("Mine", custom: true)].compactMap { $0 }
        #expect(ThemeCatalog.featured(themes).map(\.name) == ["Dracula", "Nord", "Mine"])
        #expect(ThemeCatalog.featured(themes, selected: "Zenburn").map(\.name) == ["Dracula", "Nord", "Mine", "Zenburn"])
        #expect(ThemeCatalog.featured(themes, selected: "Nord").count == 3)
        #expect(ThemeCatalog.featured(themes, selected: "Missing").count == 3)
    }

    @Test func splitAndJoin() {
        #expect(ThemeChoice.single("A").split(true, keep: .dark) == .pair(light: "A", dark: "A"))
        #expect(ThemeChoice.pair(light: "A", dark: "B").split(false, keep: .light) == .single("A"))
        #expect(ThemeChoice.pair(light: "A", dark: "B").split(false, keep: .dark) == .single("B"))
        #expect(ThemeChoice.single("A").split(false, keep: .dark) == nil)
    }
}
