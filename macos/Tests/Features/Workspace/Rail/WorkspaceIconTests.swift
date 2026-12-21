import Foundation
import Testing
@testable import Ghostty

struct WorkspaceIconTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("workspace-icon-tests-\(UUID().uuidString)", isDirectory: true)

    private func write(_ path: String, _ contents: String = "x") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
    }

    @Test func sameNameGetsSameColor() {
        #expect(WorkspaceIcons.colorIndex(for: "Fasted") == WorkspaceIcons.colorIndex(for: "fasted"))
        #expect((0..<WorkspaceIcons.palette.count).contains(WorkspaceIcons.colorIndex(for: "Bench")))
    }

    @Test func monogramIsTheFirstLetterOrDigit() {
        #expect(WorkspaceIcons.monogram(for: "fasted") == "F")
        #expect(WorkspaceIcons.monogram(for: "_3d-studio") == "3")
        #expect(WorkspaceIcons.monogram(for: "--") == "?")
    }

    @Test func findsTheLargestAppIconInANestedCatalog() throws {
        let contents = """
        {"images":[
          {"filename":"small.png","idiom":"mac","scale":"1x","size":"16x16"},
          {"filename":"big.png","idiom":"universal","platform":"ios","size":"1024x1024"},
          {"filename":"missing.png","idiom":"mac","scale":"2x","size":"512x512"}
        ]}
        """
        try write("App/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json", contents)
        try write("App/Resources/Assets.xcassets/AppIcon.appiconset/small.png")
        try write("App/Resources/Assets.xcassets/AppIcon.appiconset/big.png")
        try write("public/favicon.ico")

        let icon = WorkspaceIcons.projectIcon(in: root)
        #expect(icon?.lastPathComponent == "big.png")
    }

    @Test func prefersTheLightVariant() throws {
        let contents = """
        {"images":[
          {"appearances":[{"appearance":"luminosity","value":"dark"}],"filename":"dark.png","size":"1024x1024"},
          {"filename":"light.png","size":"1024x1024"}
        ]}
        """
        try write("App/Assets.xcassets/AppIcon.appiconset/Contents.json", contents)
        try write("App/Assets.xcassets/AppIcon.appiconset/dark.png")
        try write("App/Assets.xcassets/AppIcon.appiconset/light.png")
        #expect(WorkspaceIcons.projectIcon(in: root)?.lastPathComponent == "light.png")
    }

    @Test func findsAnIconSetUnderAnyName() throws {
        try write("macos/Assets.xcassets/Bench.appiconset/Contents.json",
                  #"{"images":[{"filename":"icon.png","idiom":"mac","scale":"2x","size":"512x512"}]}"#)
        try write("macos/Assets.xcassets/Bench.appiconset/icon.png")
        #expect(WorkspaceIcons.projectIcon(in: root)?.path.hasSuffix("Bench.appiconset/icon.png") == true)
    }

    @Test func prefersTheSetTheProjectBuildsWith() throws {
        let one = #"{"images":[{"filename":"icon.png","size":"1024x1024"}]}"#
        for name in ["AppIcon", "Beta", "Shipping"] {
            try write("ios/App/Assets.xcassets/\(name).appiconset/Contents.json", one)
            try write("ios/App/Assets.xcassets/\(name).appiconset/icon.png")
        }
        #expect(WorkspaceIcons.projectIcon(in: root)?.path.hasSuffix("AppIcon.appiconset/icon.png") == true)

        try write("ios/App.xcodeproj/project.pbxproj", """
        \t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = Shipping;
        \t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = "$(APP_ICON)";
        """)
        #expect(WorkspaceIcons.appIconNames(in: root) == ["Shipping"])
        #expect(WorkspaceIcons.projectIcon(in: root)?.path.hasSuffix("Shipping.appiconset/icon.png") == true)
    }

    @Test func readsQuotedIconNames() {
        let text = "ASSETCATALOG_COMPILER_APPICON_NAME = \"App Icon\";\nOTHER = 1;"
        #expect(WorkspaceIcons.appIconNames(inProject: text) == ["App Icon"])
    }

    @Test func skipsDependencyFolders() throws {
        try write("node_modules/pkg/Assets.xcassets/AppIcon.appiconset/Contents.json",
                  #"{"images":[{"filename":"a.png","size":"16x16","scale":"1x"}]}"#)
        try write("node_modules/pkg/Assets.xcassets/AppIcon.appiconset/a.png")
        #expect(WorkspaceIcons.projectIcon(in: root) == nil)
    }

    @Test func fallsBackToTheWebIcon() throws {
        try write("public/favicon.ico")
        try write("app/icon.png")
        #expect(WorkspaceIcons.projectIcon(in: root)?.path.hasSuffix("app/icon.png") == true)
    }

    @Test func iconSurvivesASaveAndAnUnknownField() throws {
        let context = WorkspaceContext(icon: WorkspaceIcon(symbol: "leaf", color: 6))
        let data = try JSONEncoder().encode(context)
        #expect(try JSONDecoder().decode(WorkspaceContext.self, from: data).icon == context.icon)

        let odd = #"{"id":"\#(UUID().uuidString)","icon":{"symbol":7,"color":2}}"#
        let decoded = try JSONDecoder().decode(WorkspaceContext.self, from: Data(odd.utf8))
        #expect(decoded.icon == WorkspaceIcon(color: 2))
    }
}
