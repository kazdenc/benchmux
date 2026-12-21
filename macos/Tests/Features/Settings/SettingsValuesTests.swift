import Testing
@testable import Ghostty

struct SettingsValuesTests {
    @Test(arguments: [
        (nil, 0), ("", 0), ("10%", 10), (" -5 % ", -5), ("2", nil), ("abc%", nil),
    ] as [(String?, Int?)])
    func lineHeightPercent(value: String?, expected: Int?) {
        #expect(SettingsValues.lineHeightPercent(value) == expected)
    }

    @Test func lineHeightZeroClears() {
        #expect(SettingsValues.lineHeightValue(0) == nil)
        #expect(SettingsValues.lineHeightValue(15) == "15%")
        #expect(SettingsValues.lineHeightValue(-10) == "-10%")
    }

    @Test(arguments: [
        (0.854, "0.85"), (0.9, "0.9"), (1.0, "1"), (1.4, "1"), (-1.0, "0"), (0.999, "1"),
    ])
    func opacity(value: Double, expected: String) {
        #expect(SettingsValues.opacityValue(value) == expected)
    }

    @Test func bools() {
        #expect(SettingsValues.bool("true") == true)
        #expect(SettingsValues.bool(" False ") == false)
        #expect(SettingsValues.bool(nil) == nil)
        #expect(SettingsValues.bool("yes") == nil)
    }

    @Test func fontFamily() {
        #expect(SettingsValues.fontFamily("\"Berkeley Mono\"") == "Berkeley Mono")
        #expect(SettingsValues.fontFamily("SF Mono") == "SF Mono")
        #expect(SettingsValues.fontFamily("\"\"") == nil)
        #expect(SettingsValues.fontFamily(nil) == nil)
    }

    @Test func cursorShapes() {
        #expect(CursorShape(configValue: "bar") == .bar)
        #expect(CursorShape(configValue: "block_hollow") == .hollowBlock)
        #expect(CursorShape(configValue: nil) == .block)
        #expect(CursorShape(configValue: "nonsense") == .block)
    }

    @Test(arguments: [
        (nil, WindowBlur.off), ("false", .off), ("0", .off), ("true", .blur), ("30", .blur),
        ("macos-glass-regular", .glass), ("macos-glass-clear", .clearGlass),
    ] as [(String?, WindowBlur)])
    func blur(value: String?, expected: WindowBlur) {
        #expect(WindowBlur(configValue: value) == expected)
    }

    @Test func blurWritesGhosttyValues() {
        #expect(WindowBlur.allCases.map(\.configValue) == ["false", "true", "macos-glass-regular", "macos-glass-clear"])
        #expect(WindowBlur.allCases.allSatisfy { WindowBlur(configValue: $0.configValue) == $0 })
    }

    @Test func monospacedFamiliesIncludesMenlo() {
        let families = SettingsValues.monospacedFamilies()
        #expect(families.contains("Menlo"))
        #expect(!families.contains("Helvetica"))
    }
}
