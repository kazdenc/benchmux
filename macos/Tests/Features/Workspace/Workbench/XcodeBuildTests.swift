import Foundation
import Testing
@testable import Ghostty

struct XcodeBuildTests {
    @Test func workspaceAndProjectUseTheirOwnFlag() {
        let workspace = URL(fileURLWithPath: "/p/App.xcworkspace")
        let project = URL(fileURLWithPath: "/p/App.xcodeproj")
        #expect(XcodeBuild.containerArguments(for: workspace) == ["-workspace", "/p/App.xcworkspace"])
        #expect(XcodeBuild.containerArguments(for: project) == ["-project", "/p/App.xcodeproj"])
    }

    @Test func buildTargetsTheSimulatorByUDID() {
        let arguments = XcodeBuild.buildArguments(
            document: URL(fileURLWithPath: "/p/App.xcodeproj"), scheme: "App", udid: "ABC")
        #expect(arguments == [
            "xcodebuild", "build", "-project", "/p/App.xcodeproj", "-scheme", "App", "-destination", "id=ABC",
        ])
    }

    @Test func myMacBuildsForThePlatform() {
        let project = URL(fileURLWithPath: "/p/App.xcodeproj")
        let mac = SimulatorDevice.mac
        #expect(XcodeBuild.buildArguments(document: project, scheme: "App", destination: mac.destination) == [
            "xcodebuild", "build", "-project", "/p/App.xcodeproj", "-scheme", "App", "-destination", "platform=macOS",
        ])
        #expect(XcodeBuild.settingsArguments(document: project, scheme: "App", destination: mac.destination).suffix(2)
            == ["-destination", "platform=macOS"])
        #expect(XcodeBuild.platformArguments(document: project, scheme: "App")
            == ["xcodebuild", "-showBuildSettings", "-json", "-project", "/p/App.xcodeproj", "-scheme", "App"])
    }

    @Test func platformsComeFromTheSchemesApp() {
        let settings = Data("""
        [
          {"target":"Kit","buildSettings":{"WRAPPER_EXTENSION":"framework","SUPPORTED_PLATFORMS":"macosx"}},
          {"target":"Widget","buildSettings":{"WRAPPER_EXTENSION":"app","SUPPORTED_PLATFORMS":"iphoneos iphonesimulator"}},
          {"target":"Notes","buildSettings":{"WRAPPER_EXTENSION":"app","SUPPORTED_PLATFORMS":"iphoneos iphonesimulator macosx"}}
        ]
        """.utf8)
        #expect(XcodeBuild.platforms(fromSettings: settings, scheme: "Notes") == ["iphoneos", "iphonesimulator", "macosx"])
        #expect(XcodeBuild.platforms(fromSettings: settings, scheme: "Other") == ["iphoneos", "iphonesimulator"])
        #expect(XcodeBuild.platforms(fromSettings: Data("junk".utf8), scheme: "Notes").isEmpty)
    }

    @Test func schemesComeFromProjectOrWorkspaceListings() {
        let project = Data(#"{"project":{"name":"App","schemes":["App","AppTests"],"targets":["App"]}}"#.utf8)
        let workspace = Data(#"{"workspace":{"name":"App","schemes":["Kit","App"]}}"#.utf8)
        #expect(XcodeBuild.schemes(fromList: project) == ["App", "AppTests"])
        #expect(XcodeBuild.schemes(fromList: workspace) == ["Kit", "App"])
        #expect(XcodeBuild.schemes(fromList: Data("not json".utf8)).isEmpty)
    }

    @Test func schemePickPrefersSavedThenProjectNameThenFirst() {
        let schemes = ["Kit", "Ergbook", "Widget"]
        #expect(XcodeBuild.pickScheme(from: schemes, saved: "Widget", projectNames: ["Ergbook"]) == "Widget")
        #expect(XcodeBuild.pickScheme(from: schemes, saved: "Gone", projectNames: ["Ergbook"]) == "Ergbook")
        #expect(XcodeBuild.pickScheme(from: schemes, saved: nil, projectNames: ["Other"]) == "Kit")
        #expect(XcodeBuild.pickScheme(from: [], saved: nil, projectNames: ["Ergbook"]) == nil)
    }

    @Test func productIsTheAppNamedAfterTheScheme() {
        let settings = Data("""
        [
          {"target":"Kit","buildSettings":{"WRAPPER_EXTENSION":"framework","TARGET_BUILD_DIR":"/d","WRAPPER_NAME":"Kit.framework"}},
          {"target":"Watch","buildSettings":{"WRAPPER_EXTENSION":"app","TARGET_BUILD_DIR":"/d/w","WRAPPER_NAME":"Watch.app","PRODUCT_BUNDLE_IDENTIFIER":"com.x.watch"}},
          {"target":"Ergbook","buildSettings":{"WRAPPER_EXTENSION":"app","TARGET_BUILD_DIR":"/d/Debug-iphonesimulator","WRAPPER_NAME":"Ergbook.app","PRODUCT_BUNDLE_IDENTIFIER":"com.x.ergbook"}}
        ]
        """.utf8)
        let product = XcodeBuild.product(fromSettings: settings, scheme: "Ergbook")
        #expect(product?.app.path == "/d/Debug-iphonesimulator/Ergbook.app")
        #expect(product?.bundleID == "com.x.ergbook")
        // Another scheme name falls back to the first app.
        #expect(XcodeBuild.product(fromSettings: settings, scheme: "Other")?.bundleID == "com.x.watch")
    }

    @Test func schemeWithoutAnAppHasNoProduct() {
        let settings = Data(#"[{"target":"Kit","buildSettings":{"WRAPPER_EXTENSION":"framework"}}]"#.utf8)
        #expect(XcodeBuild.product(fromSettings: settings, scheme: "Kit") == nil)
    }

    @Test func errorsAreShortenedDedupedAndLimited() {
        let log = """
        CompileSwift normal arm64
        /Users/me/App/Views/ContentView.swift:12:5: error: cannot find 'foo' in scope
        /Users/me/App/Views/ContentView.swift:12:5: error: cannot find 'foo' in scope
        /Users/me/App/Model.swift:40:9: warning: unused variable
        xcodebuild: error: Unable to find a destination
        /Users/me/App/A.swift:1:1: error: one
        /Users/me/App/B.swift:2:1: error: two
        ** BUILD FAILED **
        """
        #expect(XcodeBuild.errors(inLog: log) == [
            "ContentView.swift:12: cannot find 'foo' in scope",
            "Unable to find a destination",
            "A.swift:1: one",
        ])
        #expect(XcodeBuild.errors(inLog: "** BUILD SUCCEEDED **").isEmpty)
    }

    @Test func realDeviceBuildsSignedAndRunsThroughDevicectl() {
        let project = URL(fileURLWithPath: "/p/App.xcodeproj")
        #expect(XcodeBuild.buildArguments(document: project, scheme: "App", udid: "U", physical: true).last
            == "-allowProvisioningUpdates")
        #expect(XcodeBuild.deviceInstallArguments(udid: "U", app: URL(fileURLWithPath: "/d/App.app"))
            == ["devicectl", "device", "install", "app", "--device", "U", "/d/App.app"])
        #expect(XcodeBuild.deviceLaunchArguments(udid: "U", bundleID: "com.x.app", json: URL(fileURLWithPath: "/t/a.json"))
            == ["devicectl", "device", "process", "launch", "--terminate-existing",
                "--device", "U", "--json-output", "/t/a.json", "com.x.app"])
        #expect(XcodeBuild.deviceTerminateArguments(udid: "U", pid: 42).suffix(2) == ["--pid", "42"])
    }

    @Test func launchAnswerGivesTheProcessID() {
        let answer = Data(#"{"info":{},"result":{"process":{"processIdentifier":812,"executable":"file:///x"}}}"#.utf8)
        #expect(XcodeBuild.launchedPID(from: answer) == 812)
        #expect(XcodeBuild.launchedPID(from: Data("{}".utf8)) == nil)
    }
}
