import Foundation
import Testing
@testable import Ghostty

struct SettingsOverridesTests {
    @Test func emptyFileGetsHeaderOnFirstSet() {
        var overrides = SettingsOverrides()
        overrides.set("font-size", "14")
        #expect(overrides.text == SettingsOverrides.header + "\nfont-size = 14\n")
        #expect(overrides.value(for: "font-size") == "14")
    }

    @Test func keepsCommentsAndUnknownKeys() {
        let text = """
            # mine
            font-family = Berkeley Mono
            font-size = 12

            keybind = cmd+k=clear_screen

            """
        var overrides = SettingsOverrides(text: text)
        overrides.set("font-size", "15")
        #expect(overrides.text == """
            # mine
            font-family = Berkeley Mono
            font-size = 15

            keybind = cmd+k=clear_screen

            """)
    }

    @Test func roundTripsUntouchedText() {
        let text = "# a\n\nfont-size=11\n  theme =  Dracula  \n"
        #expect(SettingsOverrides(text: text).text == text)
        #expect(SettingsOverrides(text: text).value(for: "theme") == "Dracula")
        #expect(SettingsOverrides(text: text).value(for: "font-size") == "11")
    }

    @Test func setCollapsesRepeats() {
        var overrides = SettingsOverrides(text: "theme = A\nfont-size = 9\ntheme = B\n")
        #expect(overrides.value(for: "theme") == "B")
        overrides.set("theme", "C")
        #expect(overrides.text == "theme = C\nfont-size = 9\n")
    }

    @Test func nilRemovesEveryLine() {
        var overrides = SettingsOverrides(text: "theme = A\nfont-size = 9\ntheme = B\n")
        overrides.set("theme", nil)
        #expect(overrides.text == "font-size = 9\n")
        #expect(overrides.value(for: "theme") == nil)
    }

    @Test func commentedKeyIsIgnored() {
        let overrides = SettingsOverrides(text: "# font-size = 20\n")
        #expect(overrides.value(for: "font-size") == nil)
    }

    @Test func emptyValueReadsAsEmpty() {
        #expect(SettingsOverrides(text: "theme =\n").value(for: "theme") == "")
    }

    @Test func fileMissingLoadsEmptyAndSaveCreatesFolders() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-tests-\(UUID().uuidString)/nested/settings.ghostty")
        let file = SettingsOverridesFile(url: url)
        #expect(file.load() == SettingsOverrides())

        var overrides = file.load()
        overrides.set("font-size", "16")
        try file.save(overrides)
        #expect(file.load().value(for: "font-size") == "16")
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent())
    }

    @Test func formatDropsTrailingZero() {
        #expect(SettingsModel.format(14) == "14")
        #expect(SettingsModel.format(13.5) == "13.5")
    }
}
