import AppKit

/// What `xcodebuild` is asked and what its answers mean, kept apart from running it.
enum XcodeBuild {
    /// The app a build produced and the identifier it launches under.
    struct Product: Equatable {
        var app: URL
        var bundleID: String
    }

    /// `-workspace <path>` or `-project <path>` for the document Open in Xcode would open.
    static func containerArguments(for document: URL) -> [String] {
        [document.pathExtension == "xcworkspace" ? "-workspace" : "-project", document.path]
    }

    static func listArguments(document: URL) -> [String] {
        ["xcodebuild", "-list", "-json"] + containerArguments(for: document)
    }

    /// A real device needs a signed build, so Xcode may fetch or renew its profile.
    static func buildArguments(document: URL, scheme: String, udid: String, physical: Bool = false) -> [String] {
        buildArguments(document: document, scheme: scheme, destination: "id=\(udid)", physical: physical)
    }

    static func buildArguments(document: URL, scheme: String, destination: String, physical: Bool = false) -> [String] {
        ["xcodebuild", "build"] + containerArguments(for: document)
            + ["-scheme", scheme, "-destination", destination]
            + (physical ? ["-allowProvisioningUpdates"] : [])
    }

    static func deviceInstallArguments(udid: String, app: URL) -> [String] {
        ["devicectl", "device", "install", "app", "--device", udid, app.path]
    }

    /// Launches on a real device, ending a copy already running. The answer, with the
    /// process ID Stop needs, goes to `json`.
    static func deviceLaunchArguments(udid: String, bundleID: String, json: URL) -> [String] {
        ["devicectl", "device", "process", "launch", "--terminate-existing",
         "--device", udid, "--json-output", json.path, bundleID]
    }

    static func deviceTerminateArguments(udid: String, pid: Int) -> [String] {
        ["devicectl", "device", "process", "terminate", "--device", udid, "--pid", String(pid)]
    }

    /// The process ID in what `devicectl device process launch` wrote.
    static func launchedPID(from data: Data) -> Int? {
        struct Answer: Decodable {
            struct Result: Decodable {
                struct Process: Decodable { var processIdentifier: Int }
                var process: Process
            }
            var result: Result
        }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.result.process.processIdentifier
    }

    static func settingsArguments(document: URL, scheme: String, udid: String) -> [String] {
        settingsArguments(document: document, scheme: scheme, destination: "id=\(udid)")
    }

    static func settingsArguments(document: URL, scheme: String, destination: String) -> [String] {
        ["xcodebuild", "-showBuildSettings", "-json"] + containerArguments(for: document)
            + ["-scheme", scheme, "-destination", destination]
    }

    /// Build settings with no destination, for the platforms a scheme supports.
    static func platformArguments(document: URL, scheme: String) -> [String] {
        ["xcodebuild", "-showBuildSettings", "-json"] + containerArguments(for: document) + ["-scheme", scheme]
    }

    /// The platforms the scheme's app builds for, from `SUPPORTED_PLATFORMS`, such as
    /// ["iphoneos", "iphonesimulator", "macosx"]. The app named after the scheme wins.
    static func platforms(fromSettings data: Data, scheme: String) -> [String] {
        struct Entry: Decodable {
            var target: String?
            var buildSettings: [String: String]
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let apps = entries.filter { $0.buildSettings["WRAPPER_EXTENSION"] == "app" }
        guard let entry = apps.first(where: { $0.target == scheme }) ?? apps.first else { return [] }
        return (entry.buildSettings["SUPPORTED_PLATFORMS"] ?? "").split(separator: " ").map(String.init)
    }

    /// Scheme names from `xcodebuild -list -json`, in the order Xcode lists them.
    static func schemes(fromList data: Data) -> [String] {
        struct Listing: Decodable {
            struct Container: Decodable { var schemes: [String]? }
            var project: Container?
            var workspace: Container?
        }
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { return [] }
        return listing.workspace?.schemes ?? listing.project?.schemes ?? []
    }

    /// The scheme Run builds: the one the user picked, else one named after the project,
    /// else the first.
    static func pickScheme(from schemes: [String], saved: String?, projectNames: [String]) -> String? {
        if let saved, schemes.contains(saved) { return saved }
        for name in projectNames where schemes.contains(name) { return name }
        return schemes.first
    }

    /// The app to install, from `xcodebuild -showBuildSettings -json`. A target named after
    /// the scheme wins over other apps the scheme builds, such as a watch app.
    static func product(fromSettings data: Data, scheme: String) -> Product? {
        struct Entry: Decodable {
            var target: String?
            var buildSettings: [String: String]
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return nil }
        let apps = entries.filter { $0.buildSettings["WRAPPER_EXTENSION"] == "app" }
        guard let entry = apps.first(where: { $0.target == scheme }) ?? apps.first,
              let folder = entry.buildSettings["TARGET_BUILD_DIR"],
              let name = entry.buildSettings["WRAPPER_NAME"],
              let bundleID = entry.buildSettings["PRODUCT_BUNDLE_IDENTIFIER"], !bundleID.isEmpty else {
            return nil
        }
        return Product(
            app: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(name),
            bundleID: bundleID)
    }

    /// The first few errors in a build log, each once, with file paths cut to the file name:
    /// "ContentView.swift:12: cannot find 'foo' in scope".
    static func errors(inLog log: String, limit: Int = 3) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in log.split(whereSeparator: \.isNewline) {
            guard let range = line.range(of: "error: ") else { continue }
            let message = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !message.isEmpty else { continue }

            // "/path/File.swift:12:5: " comes before the marker for compiler errors.
            var place = ""
            let parts = line[..<range.lowerBound].split(separator: ":")
            if let path = parts.first, path.hasPrefix("/"), parts.count >= 2, Int(parts[1]) != nil {
                place = "\((String(path) as NSString).lastPathComponent):\(parts[1]): "
            }

            let text = place + message
            if seen.insert(text).inserted { result.append(text) }
            if result.count == limit { break }
        }
        return result
    }
}

/// Builds a context's Xcode project and runs it on the simulator the workbench shows.
final class WorkbenchBuildModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case building
        case installing
        /// The app was launched from here and Stop can end it.
        case running
        case failed(summary: String, errors: [String])
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var schemes: [String] = []
    /// The scheme Run builds.
    @Published private(set) var scheme: String?
    /// Whether the scheme's app builds for macOS, and for nothing else.
    @Published private(set) var supportsMac = false
    @Published private(set) var macOnly = false
    /// False until the scheme's platforms were read, or reading them failed.
    @Published private(set) var platformsKnown = false
    /// When the last good build finished and how long it took.
    @Published private(set) var lastBuild: (finished: Date, seconds: TimeInterval)?

    /// Where the last build's output went.
    let logURL: URL

    /// Called when the user picks a scheme, to remember it for the context.
    var onPickScheme: ((String) -> Void)?
    /// Called after the simulator was booted or an app launched, so the panel can catch up.
    var onDeviceChange: (() -> Void)?
    /// Called when the scheme's platforms are known, so My Mac can join the device menu.
    var onPlatformsChange: (() -> Void)?

    private let folder: URL?
    private var savedScheme: String?
    private var loadingSchemes = false
    /// Goes up with each run and each stop; a step that finishes under an old number is dropped.
    private var generation = 0
    private var launched: (device: SimulatorDevice, bundleID: String, pid: Int?)?
    private var products: [String: XcodeBuild.Product] = [:]
    private var platforms: [String: [String]] = [:]
    private var loadingPlatforms: Set<String> = []
    /// The Mac app Run opened, while it runs.
    private var macApp: NSRunningApplication?
    private var macAppObservation: NSKeyValueObservation?

    private let lock = NSLock()
    private var process: Process?

    init(folder: URL?, savedScheme: String?, id: UUID = UUID()) {
        self.folder = folder
        self.savedScheme = savedScheme
        self.logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-build-\(id.uuidString).log")
    }

    var document: URL? { SimulatorDevices.xcodeDocument(in: folder) }

    var isBusy: Bool { phase == .building || phase == .installing }

    /// Whether Stop has something to end.
    var canStop: Bool { isBusy || phase == .running }

    /// Reads the project's schemes once, for the menu and for Run.
    func loadSchemes() {
        guard schemes.isEmpty, !loadingSchemes, let document else { return }
        loadingSchemes = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let names = Self.listSchemes(document)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loadingSchemes = false
                self.apply(schemes: names)
                if names.isEmpty { self.applyPlatforms([]) }
            }
        }
    }

    func pick(scheme name: String) {
        savedScheme = name
        scheme = name
        onPickScheme?(name)
        loadPlatforms()
    }

    /// Brings the Mac app Run opened to the front.
    func showApp() {
        macApp?.activate()
    }

    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    /// Builds for the device, installs the app and launches it, as Xcode's Run does. With
    /// `launching` false it stops after the build, as Xcode's Build does.
    func run(on device: SimulatorDevice, launching: Bool = true) {
        guard !isBusy, let document else { return }
        generation += 1
        let generation = generation
        let knownScheme = scheme
        let log = logURL
        let started = Date()
        phase = .building

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // The scheme list may not have loaded yet when Run is the first thing pressed.
            var scheme = knownScheme
            if scheme == nil {
                let names = Self.listSchemes(document)
                scheme = DispatchQueue.main.sync { () -> String? in
                    self?.apply(schemes: names)
                    return self?.scheme
                }
            }
            guard let self, let scheme else {
                self?.finish(generation, .failed(
                    summary: "Couldn't find a scheme to build in \(document.lastPathComponent).", errors: []))
                return
            }

            let status = self.build(
                XcodeBuild.buildArguments(
                    document: document, scheme: scheme, destination: device.destination, physical: device.isPhysical),
                log: log)
            guard self.isCurrent(generation) else { return }
            guard status == 0 else {
                let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                self.finish(generation, .failed(summary: "Build failed", errors: XcodeBuild.errors(inLog: text)))
                return
            }

            DispatchQueue.main.async {
                guard self.generation == generation else { return }
                self.lastBuild = (Date(), Date().timeIntervalSince(started))
            }
            guard launching else {
                self.finish(generation, .idle)
                return
            }
            self.set(generation, .installing)
            let key = "\(scheme)|\(device.udid)"
            var product = DispatchQueue.main.sync { self.products[key] }
            if product == nil {
                let settings = WorkbenchSimulatorModel.run("/usr/bin/xcrun", XcodeBuild.settingsArguments(
                    document: document, scheme: scheme, destination: device.destination), mergeErrors: false)
                product = XcodeBuild.product(fromSettings: Data(settings.output.utf8), scheme: scheme)
            }
            guard let product else {
                self.finish(generation, .failed(
                    summary: "Built \(scheme), but it has no app to run on \(device.isMac ? "this Mac" : "a simulator").",
                    errors: []))
                return
            }
            guard self.isCurrent(generation) else { return }

            if device.isMac {
                DispatchQueue.main.async {
                    guard self.generation == generation else { return }
                    self.products[key] = product
                    self.openMacApp(product, generation: generation)
                }
                return
            }

            if !device.isPhysical {
                let boot = WorkbenchSimulatorModel.run("/usr/bin/xcrun", ["simctl", "boot", device.udid])
                if boot.status != 0 && !boot.output.contains("current state: Booted") {
                    self.finish(generation, .failed(
                        summary: "Couldn't boot \(device.name).", errors: [Self.tidy(boot.output)]))
                    return
                }
            }
            let install = WorkbenchSimulatorModel.run("/usr/bin/xcrun", device.isPhysical
                ? XcodeBuild.deviceInstallArguments(udid: device.udid, app: product.app)
                : ["simctl", "install", device.udid, product.app.path])
            guard install.status == 0 else {
                self.finish(generation, .failed(
                    summary: "Couldn't install the app on \(device.name).", errors: [Self.lastLines(install.output)]))
                return
            }
            let answer = FileManager.default.temporaryDirectory
                .appendingPathComponent("workspace-launch-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: answer) }
            let launch = WorkbenchSimulatorModel.run("/usr/bin/xcrun", device.isPhysical
                ? XcodeBuild.deviceLaunchArguments(udid: device.udid, bundleID: product.bundleID, json: answer)
                : ["simctl", "launch", "--terminate-running-process", device.udid, product.bundleID])
            guard launch.status == 0 else {
                self.finish(generation, .failed(
                    summary: "Couldn't launch the app on \(device.name).", errors: [Self.lastLines(launch.output)]))
                return
            }
            let pid = (try? Data(contentsOf: answer)).flatMap(XcodeBuild.launchedPID(from:))

            DispatchQueue.main.async {
                guard self.generation == generation else { return }
                self.products[key] = product
                self.launched = (device, product.bundleID, pid)
                self.phase = .running
                self.onDeviceChange?()
            }
        }
    }

    /// Ends the build in progress, or the app Run launched.
    func stop() {
        generation += 1
        lock.lock()
        let process = self.process
        lock.unlock()
        process?.terminate()

        macApp?.terminate()
        forgetMacApp()

        if phase == .running, let launched {
            DispatchQueue.global(qos: .userInitiated).async {
                let udid = launched.device.udid
                if !launched.device.isPhysical {
                    _ = WorkbenchSimulatorModel.run(
                        "/usr/bin/xcrun", ["simctl", "terminate", udid, launched.bundleID])
                } else if let pid = launched.pid {
                    _ = WorkbenchSimulatorModel.run(
                        "/usr/bin/xcrun", XcodeBuild.deviceTerminateArguments(udid: udid, pid: pid))
                }
            }
        }
        launched = nil
        phase = .idle
    }

    // MARK: Private

    private func apply(schemes names: [String]) {
        guard !names.isEmpty else { return }
        schemes = names
        scheme = XcodeBuild.pickScheme(
            from: names, saved: savedScheme, projectNames: SimulatorDevices.projectNames(in: folder))
        loadPlatforms()
    }

    /// Reads which platforms the scheme builds for, once per scheme. Takes a few seconds.
    private func loadPlatforms() {
        guard let scheme, let document else { return }
        if let known = platforms[scheme] {
            applyPlatforms(known)
            return
        }
        guard loadingPlatforms.insert(scheme).inserted else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = WorkbenchSimulatorModel.run(
                "/usr/bin/xcrun", XcodeBuild.platformArguments(document: document, scheme: scheme), mergeErrors: false)
            let found = XcodeBuild.platforms(fromSettings: Data(result.output.utf8), scheme: scheme)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loadingPlatforms.remove(scheme)
                self.platforms[scheme] = found
                if self.scheme == scheme { self.applyPlatforms(found) }
            }
        }
    }

    private func applyPlatforms(_ found: [String]) {
        let mac = found.contains("macosx")
        let only = mac && found.allSatisfy { $0 == "macosx" }
        guard mac != supportsMac || only != macOnly || !platformsKnown else { return }
        supportsMac = mac
        macOnly = only
        platformsKnown = true
        onPlatformsChange?()
    }

    /// Opens a fresh copy of the built app, quitting the copy Run opened before and any
    /// other copy of this same build.
    private func openMacApp(_ product: XcodeBuild.Product, generation: Int) {
        macApp?.terminate()
        forgetMacApp()
        let built = product.app.standardizedFileURL
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: product.bundleID)
        where app.bundleURL?.standardizedFileURL == built {
            app.terminate()
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: product.app, configuration: configuration) { [weak self] app, error in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                guard let app else {
                    self.phase = .failed(
                        summary: "Couldn't open \(product.app.lastPathComponent).",
                        errors: [error?.localizedDescription ?? "macOS gave no reason."])
                    return
                }
                self.macApp = app
                // An app that quits by itself, or is quit by hand, reads as stopped.
                self.macAppObservation = app.observe(\.isTerminated, options: [.new]) { [weak self] app, _ in
                    DispatchQueue.main.async {
                        guard let self, self.macApp === app, app.isTerminated else { return }
                        self.forgetMacApp()
                        if self.phase == .running { self.phase = .idle }
                    }
                }
                self.phase = app.isTerminated ? .idle : .running
                self.onDeviceChange?()
            }
        }
    }

    private func forgetMacApp() {
        macAppObservation?.invalidate()
        macAppObservation = nil
        macApp = nil
    }

    private func isCurrent(_ generation: Int) -> Bool {
        DispatchQueue.main.sync { self.generation == generation }
    }

    private func set(_ generation: Int, _ phase: Phase) {
        DispatchQueue.main.async {
            guard self.generation == generation else { return }
            self.phase = phase
        }
    }

    private func finish(_ generation: Int, _ phase: Phase) {
        set(generation, phase)
    }

    /// Runs `xcodebuild` with its output in the log file. Stop ends it through `process`.
    private func build(_ arguments: [String], log: URL) -> Int32 {
        FileManager.default.createFile(atPath: log.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: log) else { return -1 }
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardOutput = handle
        process.standardError = handle
        do {
            try process.run()
        } catch {
            handle.write(Data("error: \(error.localizedDescription)\n".utf8))
            return -1
        }
        lock.lock()
        self.process = process
        lock.unlock()
        process.waitUntilExit()
        lock.lock()
        self.process = nil
        lock.unlock()
        return process.terminationStatus
    }

    private static func listSchemes(_ document: URL) -> [String] {
        let result = WorkbenchSimulatorModel.run(
            "/usr/bin/xcrun", XcodeBuild.listArguments(document: document), mergeErrors: false)
        return XcodeBuild.schemes(fromList: Data(result.output.utf8))
    }

    /// The end of a tool's output, where `devicectl` puts the reason after its progress lines.
    private static func lastLines(_ output: String) -> String {
        tidy(output).split(whereSeparator: \.isNewline).suffix(3).joined(separator: "\n")
    }

    private static func tidy(_ output: String) -> String {
        output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
