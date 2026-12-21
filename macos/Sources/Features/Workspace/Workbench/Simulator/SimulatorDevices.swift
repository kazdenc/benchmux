import Foundation

/// A place to run the app: a simulator from `xcrun simctl list devices available -j`, or a
/// real device from `xcrun devicectl list devices`.
struct SimulatorDevice: Equatable, Identifiable {
    var udid: String
    var name: String
    /// A simulator's state as `simctl` gives it; "Connected" or "Disconnected" for a real device.
    var state: String
    /// Runtime as people read it, such as "iOS 27.2".
    var runtime: String
    /// A real device. Apps run on it; its screen can't be shown.
    var isPhysical = false
    /// This Mac. Apps open in their own window.
    var isMac = false

    var id: String { udid }
    var isBooted: Bool { !isPhysical && !isMac && state == "Booted" }
    var isConnected: Bool { isPhysical && state == "Connected" }

    /// What `xcodebuild -destination` takes for it.
    var destination: String { isMac ? "platform=macOS" : "id=\(udid)" }

    /// Listed first when the scheme builds for macOS.
    static let mac = SimulatorDevice(udid: "my-mac", name: "My Mac", state: "Ready", runtime: "macOS", isMac: true)
}

/// Reads the simulator list and decides which simulator a context mirrors.
enum SimulatorDevices {
    /// Parses `simctl list devices available -j`. Devices come back sorted by name, the
    /// newest runtime first among those that share one.
    static func parse(_ data: Data) -> [SimulatorDevice] {
        struct Listing: Decodable {
            struct Device: Decodable {
                var udid: String
                var name: String
                var state: String
                var isAvailable: Bool?
            }
            var devices: [String: [Device]]
        }

        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { return [] }
        var result: [SimulatorDevice] = []
        for (runtimeID, devices) in listing.devices {
            let runtime = runtimeName(runtimeID)
            for device in devices where device.isAvailable ?? true {
                result.append(SimulatorDevice(
                    udid: device.udid, name: device.name, state: device.state, runtime: runtime))
            }
        }
        return result.sorted { a, b in
            if a.name != b.name { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            return a.runtime.localizedStandardCompare(b.runtime) == .orderedDescending
        }
    }

    /// Parses `devicectl list devices --json-output`, keeping paired real devices, by name.
    /// The listing also holds simulators, and newer Xcodes move every field under
    /// `properties`; both shapes are read.
    static func parsePhysical(_ data: Data) -> [SimulatorDevice] {
        struct Listing: Decodable {
            struct Device: Decodable {
                struct Old: Decodable {
                    var name: String?
                    var osVersionNumber: String?
                    var udid: String?
                    var platform: String?
                    var reality: String?
                    var tunnelState: String?
                    var pairingState: String?
                    var state: String?

                    enum CodingKeys: String, CodingKey, CaseIterable {
                        case name, osVersionNumber, udid, platform, reality, tunnelState, pairingState, state
                    }

                    /// A field that changed type in a newer Xcode reads as missing.
                    init(from decoder: Decoder) throws {
                        let container = try decoder.container(keyedBy: CodingKeys.self)
                        func text(_ key: CodingKeys) -> String? { try? container.decode(String.self, forKey: key) }
                        name = text(.name)
                        osVersionNumber = text(.osVersionNumber)
                        udid = text(.udid)
                        platform = text(.platform)
                        reality = text(.reality)
                        tunnelState = text(.tunnelState)
                        pairingState = text(.pairingState)
                        state = text(.state)
                    }
                }
                struct Properties: Decodable {
                    var state: Old?
                    var software: Old?
                    var hardware: Old?
                    var connection: Old?
                }
                var deviceProperties: Old?
                var hardwareProperties: Old?
                var connectionProperties: Old?
                var properties: Properties?
            }
            struct Result: Decodable { var devices: [Device] }
            var result: Result
        }

        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { return [] }
        var result: [SimulatorDevice] = []
        for device in listing.result.devices {
            let hardware = device.properties?.hardware ?? device.hardwareProperties
            let connection = device.properties?.connection ?? device.connectionProperties
            guard hardware?.reality != "simulated",
                  connection?.pairingState ?? "paired" == "paired",
                  let udid = hardware?.udid,
                  let name = device.properties?.state?.name ?? device.deviceProperties?.name else { continue }
            let version = device.properties?.software?.osVersionNumber ?? device.deviceProperties?.osVersionNumber
            let connected = (connection?.state ?? connection?.tunnelState) == "connected"
            result.append(SimulatorDevice(
                udid: udid,
                name: name,
                state: connected ? "Connected" : "Disconnected",
                runtime: [hardware?.platform, version].compactMap { $0 }.joined(separator: " "),
                isPhysical: true))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-27-2" reads as "iOS 27.2".
    static func runtimeName(_ id: String) -> String {
        let last = id.split(separator: ".").last.map(String.init) ?? id
        guard let dash = last.firstIndex(of: "-") else { return last }
        let platform = last[..<dash]
        let version = last[last.index(after: dash)...].replacingOccurrences(of: "-", with: ".")
        return "\(platform) \(version)"
    }

    /// The simulator a context mirrors: My Mac for a scheme that builds only for macOS,
    /// else the one the user picked, else a device named after the project, else a booted
    /// one. A device is named after a project when it carries the project's name, alone or
    /// after a prefix and a hyphen ("Ergbook", "Dev-Ergbook"), in any letter case. The
    /// booted fallback waits (`fallBackToBooted`) until the scheme's platforms are known,
    /// so a Mac project never shows another project's simulator.
    static func pick(
        from devices: [SimulatorDevice],
        saved: String?,
        projectNames: [String],
        macOnly: Bool = false,
        fallBackToBooted: Bool = true
    ) -> SimulatorDevice? {
        // Among devices that qualify, a booted one wins.
        func first(where matches: (SimulatorDevice) -> Bool) -> SimulatorDevice? {
            let found = devices.filter(matches)
            return found.first(where: \.isBooted) ?? found.first
        }
        // A Mac app runs nowhere else, whatever was picked before.
        if macOnly, let mac = devices.first(where: \.isMac) { return mac }
        if let saved, let device = first(where: { $0.name == saved }) { return device }
        for name in projectNames {
            let own = name.lowercased(), prefixed = "-" + own
            if let device = first(where: { !$0.isMac && $0.name.lowercased() == own })
                ?? first(where: { !$0.isMac && $0.name.lowercased().hasSuffix(prefixed) }) {
                return device
            }
        }
        return fallBackToBooted ? devices.first(where: \.isBooted) : nil
    }

    /// Names a project's simulator may carry: the folder name and the name of each Xcode
    /// project or workspace at its top.
    static func projectNames(in folder: URL?, fileManager: FileManager = .default) -> [String] {
        guard let folder else { return [] }
        var names = [folder.lastPathComponent]
        let entries = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
        for entry in entries.sorted() where entry.hasSuffix(".xcodeproj") || entry.hasSuffix(".xcworkspace") {
            let name = (entry as NSString).deletingPathExtension
            if !names.contains(name) { names.append(name) }
        }
        // A project one folder down, as `ios/Atlas.xcodeproj`, names the app too.
        if let nested = xcodeDocument(in: folder, fileManager: fileManager)?.deletingPathExtension().lastPathComponent,
           !names.contains(nested) {
            names.append(nested)
        }
        return names
    }

    /// Folders that never hold the project's own Xcode project or asset catalog.
    static let skippedFolders: Set<String> = [
        "node_modules", "Pods", "build", "DerivedData", ".build", ".git", "Carthage", "dist", ".next",
    ]

    /// Subfolders looked in first for an Xcode project, as `ios/` in a web project.
    static let appFolders = ["ios", "macos", "apple"]

    /// The Xcode workspace or project to open for a folder: the one at its top, else the
    /// one in a direct subfolder, `ios`, `macos` and `apple` first. A workspace wins over
    /// a project in the same folder.
    static func xcodeDocument(in folder: URL?, fileManager: FileManager = .default) -> URL? {
        guard let folder else { return nil }
        let entries = ((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        if let found = document(among: entries, in: folder) { return found }

        let plain = entries.filter { !$0.hasPrefix(".") && !$0.contains(".") && !skippedFolders.contains($0) }
        let ordered = appFolders.filter(plain.contains) + plain.filter { !appFolders.contains($0) }
        for name in ordered {
            let child = folder.appendingPathComponent(name, isDirectory: true)
            guard let inner = try? fileManager.contentsOfDirectory(atPath: child.path) else { continue }
            if let found = document(among: inner.sorted(), in: child) { return found }
        }
        return nil
    }

    private static func document(among entries: [String], in folder: URL) -> URL? {
        // A project's own `project.xcworkspace` lives inside the `.xcodeproj`, never beside it.
        let pick = entries.first { $0.hasSuffix(".xcworkspace") } ?? entries.first { $0.hasSuffix(".xcodeproj") }
        return pick.map { folder.appendingPathComponent($0) }
    }
}
