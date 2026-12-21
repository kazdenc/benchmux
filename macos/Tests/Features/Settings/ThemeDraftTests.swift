import AppKit
import Foundation
import Testing
@testable import Ghostty

struct ThemeDraftTests {
    private let source = """
        palette = 0=#45475A
        palette = 1=#f38ba8
        background = #1e1e2e
        foreground = #cdd6f4
        cursor-color = #f5e0dc
        window-theme = dark
        # a comment
        """

    @Test func readsColorsLowercasedAndKeepsOtherKeys() {
        let draft = ThemeDraft(text: source)
        #expect(draft.color("background") == "#1e1e2e")
        #expect(draft.paletteColor(0) == "#45475a")
        #expect(draft.extraLines == ["window-theme = dark"])
        #expect(draft.basedOn == nil)
    }

    @Test func missingColorsFallBackLikeGhostty() {
        let draft = ThemeDraft(text: source)
        #expect(draft.color("cursor-text") == "#1e1e2e")
        #expect(draft.color("selection-background") == "#cdd6f4")
        #expect(draft.paletteColor(5) == "#cdd6f4")
    }

    @Test func writesOnlyWhatIsSet() {
        var draft = ThemeDraft(text: source, basedOn: "Catppuccin Mocha")
        draft.setColor("selection-background", "#ff0000")
        draft.setPalette(15, "#00ff00")
        #expect(draft.text == """
            # Based on: Catppuccin Mocha
            window-theme = dark
            palette = 0=#45475a
            palette = 1=#f38ba8
            palette = 15=#00ff00
            background = #1e1e2e
            foreground = #cdd6f4
            cursor-color = #f5e0dc
            selection-background = #ff0000

            """)
    }

    @Test func basedOnSurvivesARoundTrip() {
        let saved = ThemeDraft(text: source, basedOn: "Mocha").text
        let reread = ThemeDraft(text: saved)
        #expect(reread.basedOn == "Mocha")
        #expect(reread == ThemeDraft(text: source, basedOn: "Mocha"))
    }

    @Test func savedFileParsesAsATheme() throws {
        let text = ThemeDraft(text: source).text
        let theme = try #require(ThemeInfo.parse(name: "x", text: text, url: URL(fileURLWithPath: "/x"), isCustom: true))
        #expect(theme.background.themeHex == "#1e1e2e")
        #expect(theme.palette[1].themeHex == "#f38ba8")
    }

    private var themes: [ThemeInfo] {
        [("Dracula", false), ("Mine", true), ("Dracula copy", true)].compactMap {
            ThemeInfo.parse(name: $0.0, text: "background = #000\n", url: URL(fileURLWithPath: "/x"), isCustom: $0.1)
        }
    }

    @Test(arguments: [
        ("", "Enter a name."),
        ("   ", "Enter a name."),
        (".hidden", "A name can't start with a dot or contain / , or :."),
        ("a/b", "A name can't start with a dot or contain / , or :."),
        ("light:x", "A name can't start with a dot or contain / , or :."),
        ("dracula", "A built-in theme has this name."),
        ("MINE", "You already have a theme with this name."),
    ])
    func rejectsBadNames(name: String, problem: String) {
        #expect(ThemeDraft.nameProblem(name, themes: themes, editing: nil) == problem)
    }

    @Test func acceptsFreeNamesAndTheEditedThemesOwn() {
        #expect(ThemeDraft.nameProblem("Night", themes: themes, editing: nil) == nil)
        #expect(ThemeDraft.nameProblem("mine", themes: themes, editing: "Mine") == nil)
    }

    @Test func copyNameSkipsTakenOnes() {
        #expect(ThemeDraft.copyName(of: "Mine", themes: themes) == "Mine copy")
        #expect(ThemeDraft.copyName(of: "Dracula", themes: themes) == "Dracula copy 2")
    }

    @Test func hexOfColor() {
        #expect(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1).themeHex == "#ff8000")
    }

    @Test func replacingInAChoice() {
        let pair = ThemeChoice.pair(light: "A", dark: "B")
        #expect(pair.replacing("A", with: "C") == .pair(light: "C", dark: "B"))
        #expect(pair.replacing("A", with: nil) == .single("B"))
        #expect(ThemeChoice.pair(light: "A", dark: "A").replacing("A", with: nil) == nil)
        #expect(ThemeChoice.single("A").replacing("A", with: "C") == .single("C"))
        #expect(ThemeChoice.single("A").replacing("A", with: nil) == nil)
        #expect(ThemeChoice.single("A").replacing("Z", with: nil) == .single("A"))
    }
}
