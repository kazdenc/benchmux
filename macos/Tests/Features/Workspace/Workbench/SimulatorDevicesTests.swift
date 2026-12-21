import Foundation
import Testing
@testable import Ghostty

struct SimulatorDevicesTests {
    private static let listing = """
    {
      "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
          { "udid": "A", "name": "iPhone 18", "state": "Shutdown", "isAvailable": true },
          { "udid": "B", "name": "Lab-Fasted", "state": "Booted", "isAvailable": true },
          { "udid": "C", "name": "Lab-Ergbook", "state": "Shutdown", "isAvailable": true },
          { "udid": "D", "name": "Lab-Gone", "state": "Shutdown", "isAvailable": false }
        ],
        "com.apple.CoreSimulator.SimRuntime.iOS-26-0": [
          { "udid": "E", "name": "Lab-Ergbook", "state": "Shutdown", "isAvailable": true }
        ]
      }
    }
    """

    private var devices: [SimulatorDevice] { SimulatorDevices.parse(Data(Self.listing.utf8)) }

    @Test func parsesAvailableDevicesByNameThenNewestRuntime() {
        #expect(devices.map(\.udid) == ["A", "C", "E", "B"])
        #expect(devices.map(\.runtime) == ["iOS 27.2", "iOS 27.2", "iOS 26.0", "iOS 27.2"])
    }

    @Test func badJSONIsEmpty() {
        #expect(SimulatorDevices.parse(Data("nope".utf8)).isEmpty)
    }

    @Test(arguments: [
        ("com.apple.CoreSimulator.SimRuntime.iOS-27-2", "iOS 27.2"),
        ("com.apple.CoreSimulator.SimRuntime.watchOS-12-0", "watchOS 12.0"),
        ("odd", "odd"),
    ])
    func runtimeNames(id: String, expected: String) {
        #expect(SimulatorDevices.runtimeName(id) == expected)
    }

    @Test func savedPickWins() {
        let device = SimulatorDevices.pick(from: devices, saved: "iPhone 18", projectNames: ["Fasted"])
        #expect(device?.udid == "A")
    }

    @Test func projectDeviceBeatsBootedOne() {
        let device = SimulatorDevices.pick(from: devices, saved: nil, projectNames: ["Ergbook"])
        #expect(device?.name == "Lab-Ergbook")
    }

    @Test func projectDeviceMatchesAnyPrefixAndLetterCase() {
        let list = [
            SimulatorDevice(udid: "1", name: "iPhone 18", state: "Booted", runtime: "iOS 27.2"),
            SimulatorDevice(udid: "2", name: "Dev-Notes", state: "Shutdown", runtime: "iOS 27.2"),
            SimulatorDevice(udid: "3", name: "Footnotes", state: "Shutdown", runtime: "iOS 27.2"),
        ]
        #expect(SimulatorDevices.pick(from: list, saved: nil, projectNames: ["notes"])?.udid == "2")
    }

    @Test func aDeviceWithTheProjectsOwnNameBeatsAPrefixedOne() {
        let list = [
            SimulatorDevice(udid: "1", name: "Dev-Notes", state: "Booted", runtime: "iOS 27.2"),
            SimulatorDevice(udid: "2", name: "Notes", state: "Shutdown", runtime: "iOS 27.2"),
        ]
        #expect(SimulatorDevices.pick(from: list, saved: nil, projectNames: ["Notes"])?.udid == "2")
    }

    @Test func missingSavedFallsBackToProject() {
        let device = SimulatorDevices.pick(from: devices, saved: "Deleted", projectNames: ["Fasted"])
        #expect(device?.udid == "B")
    }

    @Test func fallsBackToBooted() {
        let device = SimulatorDevices.pick(from: devices, saved: nil, projectNames: ["Unknown"])
        #expect(device?.udid == "B")
    }

    @Test func nothingBootedNothingNamedIsNil() {
        let shutDown = devices.filter { !$0.isBooted }
        #expect(SimulatorDevices.pick(from: shutDown, saved: nil, projectNames: ["Unknown"]) == nil)
    }

    @Test func sameNamePrefersBooted() {
        let twins = [
            SimulatorDevice(udid: "1", name: "Lab-X", state: "Shutdown", runtime: "iOS 27.2"),
            SimulatorDevice(udid: "2", name: "Lab-X", state: "Booted", runtime: "iOS 26.0"),
        ]
        #expect(SimulatorDevices.pick(from: twins, saved: nil, projectNames: ["X"])?.udid == "2")
    }

    @Test func projectNamesAndXcodeDocument() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimulatorDevicesTests-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appendingPathComponent("Rowing.xcodeproj"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        #expect(SimulatorDevices.projectNames(in: folder) == [folder.lastPathComponent, "Rowing"])
        #expect(SimulatorDevices.xcodeDocument(in: folder)?.lastPathComponent == "Rowing.xcodeproj")

        try fm.createDirectory(at: folder.appendingPathComponent("Rowing.xcworkspace"), withIntermediateDirectories: true)
        #expect(SimulatorDevices.xcodeDocument(in: folder)?.lastPathComponent == "Rowing.xcworkspace")
        #expect(SimulatorDevices.projectNames(in: nil).isEmpty)
    }

    @Test func physicalListingKeepsPairedRealDevicesInEitherShape() {
        let listing = Data("""
        {"result":{"devices":[
          {"identifier":"A","deviceProperties":{"name":"Sim Phone","osVersionNumber":"27.2"},
           "hardwareProperties":{"udid":"SIM","platform":"iOS","reality":"simulated"},
           "connectionProperties":{"pairingState":"paired","tunnelState":"disconnected"}},
          {"identifier":"B","deviceProperties":{"name":"Zed","osVersionNumber":"26.5.2"},
           "hardwareProperties":{"udid":"OLD-1","platform":"iOS","reality":"physical"},
           "connectionProperties":{"pairingState":"paired","tunnelState":"disconnected"}},
          {"identifier":"C","properties":{
             "state":{"name":"Ned"},
             "software":{"osVersionNumber":"27.2.1","osBuildVersions":{"x":1}},
             "hardware":{"udid":"NEW-1","platform":"iOS","reality":"physical","cpuType":{"type":1}},
             "connection":{"pairingState":"paired","state":"connected"}}},
          {"identifier":"D","deviceProperties":{"name":"Stranger"},
           "hardwareProperties":{"udid":"X","platform":"iOS","reality":"physical"},
           "connectionProperties":{"pairingState":"unpaired"}}
        ]}}
        """.utf8)
        let devices = SimulatorDevices.parsePhysical(listing)
        #expect(devices == [
            SimulatorDevice(udid: "NEW-1", name: "Ned", state: "Connected", runtime: "iOS 27.2.1", isPhysical: true),
            SimulatorDevice(udid: "OLD-1", name: "Zed", state: "Disconnected", runtime: "iOS 26.5.2", isPhysical: true),
        ])
        #expect(devices[0].isConnected && !devices[0].isBooted)
        #expect(SimulatorDevices.parsePhysical(Data("{}".utf8)).isEmpty)
    }

    @Test func savedRealDeviceIsPickedAndNeverTheFallback() {
        let phone = SimulatorDevice(udid: "P", name: "Ned", state: "Connected", runtime: "iOS 27.2", isPhysical: true)
        let sim = SimulatorDevice(udid: "S", name: "iPhone 17", state: "Booted", runtime: "iOS 27.2")
        #expect(SimulatorDevices.pick(from: [phone, sim], saved: "Ned", projectNames: []) == phone)
        #expect(SimulatorDevices.pick(from: [phone, sim], saved: nil, projectNames: []) == sim)
        #expect(SimulatorDevices.pick(from: [phone], saved: nil, projectNames: []) == nil)
    }

    @Test func myMacIsPickedForMacOnlySchemesAndTheBootedFallbackCanWait() {
        let mac = SimulatorDevice.mac
        let lab = SimulatorDevice(udid: "L", name: "Lab-Notes", state: "Shutdown", runtime: "iOS 27.2")
        #expect(SimulatorDevices.pick(from: [mac, lab], saved: nil, projectNames: ["Notes"], macOnly: true) == mac)
        #expect(SimulatorDevices.pick(from: [mac, lab], saved: nil, projectNames: ["Notes"]) == lab)
        #expect(SimulatorDevices.pick(from: [mac, lab], saved: "My Mac", projectNames: ["Notes"]) == mac)
        #expect(SimulatorDevices.pick(from: [mac, lab], saved: "Lab-Notes", projectNames: [], macOnly: true) == mac)
        // Until the platforms are known, another project's booted simulator is not shown.
        let other = SimulatorDevice(udid: "O", name: "Lab-Fasted", state: "Booted", runtime: "iOS 27.2")
        #expect(SimulatorDevices.pick(from: [other], saved: nil, projectNames: ["Tabula"], fallBackToBooted: false) == nil)
        #expect(SimulatorDevices.pick(from: [other], saved: nil, projectNames: ["Tabula"]) == other)
        #expect(!mac.isBooted && !mac.isPhysical && mac.destination == "platform=macOS")
        #expect(lab.destination == "id=L")
    }
}

struct SimulatorInputTests {
    @Test func quickPressIsATap() {
        #expect(SimulatorInput.gesture(from: (100, 200), to: (103, 204), duration: 0.1) == "tap -x 100.0 -y 200.0")
    }

    @Test func heldPressIsALongPress() {
        #expect(SimulatorInput.gesture(from: (100, 200), to: (100, 200), duration: 0.8)
            == "touch -x 100.0 -y 200.0 --down --up --delay 0.80")
    }

    @Test func travelIsASwipeAtItsOwnSpeed() {
        #expect(SimulatorInput.gesture(from: (200, 600), to: (200, 300), duration: 0.25)
            == "swipe --start-x 200.0 --start-y 600.0 --end-x 200.0 --end-y 300.0 --duration 0.25")
        // Very fast and very slow drags stay inside what the simulator handles well.
        #expect(SimulatorInput.gesture(from: (0, 0), to: (0, 300), duration: 0.01).hasSuffix("--duration 0.08"))
        #expect(SimulatorInput.gesture(from: (0, 0), to: (0, 300), duration: 9).hasSuffix("--duration 1.50"))
    }

    @Test func typeQuotesText() {
        #expect(SimulatorInput.type("hi there") == "type 'hi there'")
        #expect(SimulatorInput.type("it's") == "type 'it'\\''s'")
        #expect(SimulatorInput.type("a\r") == "type 'a'")
        #expect(SimulatorInput.type("\r") == nil)
        #expect(SimulatorInput.type("") == nil)
    }

    @Test func specialKeys() {
        #expect(SimulatorInput.key(forMacKeyCode: 36) == "key 40")
        #expect(SimulatorInput.key(forMacKeyCode: 51) == "key 42")
        #expect(SimulatorInput.key(forMacKeyCode: 126) == "key 82")
        #expect(SimulatorInput.key(forMacKeyCode: 0) == nil)
    }

    @Test func pointsScaleAndStayOnScreen() {
        let screen = SimulatorInput.Screen(width: 402, height: 874)
        let middle = SimulatorInput.point(u: 0.5, v: 0.5, on: screen)
        #expect(middle.x == 201 && middle.y == 437)
        let outside = SimulatorInput.point(u: 1.4, v: -0.2, on: screen)
        #expect(outside.x == 401 && outside.y == 0)
    }

    @Test func readsScreenFromDisplaysReply() {
        let reply = """
        {"command":"displays","data":{"result":{"activeScreen":{"height":874,"id":1,"orientation":"portrait",\
        "scale":3,"width":402},"name":"Lab-Fasted"}},"didError":false}
        """
        #expect(SimulatorInput.screen(fromReply: Data(reply.utf8)) == SimulatorInput.Screen(width: 402, height: 874))

        let other = #"{"command":"touch","data":{"result":{"outcome":"completed"}},"didError":false}"#
        #expect(SimulatorInput.screen(fromReply: Data(other.utf8)) == nil)
        #expect(SimulatorInput.screen(fromReply: Data("junk".utf8)) == nil)
    }
}
