import AppKit
import IOSurface
import SwiftUI

/// One context's simulator view. The panel shows the simulator's own screen surface, read
/// through `SimulatorFramebuffer`, so it needs no permission and no Simulator window.
/// Clicks, drags, scrolling and typing go to the simulator through `SimulatorInput`.
final class WorkbenchSimulatorModel: ObservableObject {
    enum Status: Equatable {
        case starting
        case noDevice
        case shutDown
        case booting
        case noScreen
        /// A real device is picked: apps run on it and there is no screen to show.
        case physical
        /// My Mac is picked: the app opens in its own window.
        case mac
        case mirroring
        case failed(String)
    }

    @Published private(set) var status: Status = .starting
    @Published private(set) var devices: [SimulatorDevice] = []
    @Published private(set) var device: SimulatorDevice?
    /// Whether touches and keys reach the simulator. False without `axe` installed.
    @Published private(set) var interactive = false

    /// The view the screen lands in. The model keeps it so a context switch doesn't drop it.
    let mirrorView = SimulatorMirrorView()

    private let folder: URL?
    private var savedName: String?
    private var timer: Timer?
    private var refreshing = false
    private var active = false
    /// The device whose screen is showing.
    private var mirroredUDID: String?
    private var input: SimulatorInput?
    /// The simulator's screen in points, which touch coordinates use.
    private var screen: SimulatorInput.Screen?
    /// The press in progress: where it began and when.
    private var gesture: (start: (x: Double, y: Double), began: Date)?
    /// Set when the scheme's platforms change: the next refresh picks a device again
    /// even while a screen is showing.
    private var repick = false
    /// While booting, "shut down" and "no screen" wait until this passes.
    private var bootDeadline: Date?

    /// Called when the user picks a simulator, to remember it for the context.
    var onPick: ((String) -> Void)?

    /// Builds the project and runs it on the device shown.
    let build: WorkbenchBuildModel

    init(folder: URL?, savedName: String?, savedScheme: String? = nil) {
        self.folder = folder
        self.savedName = savedName
        self.build = WorkbenchBuildModel(folder: folder, savedScheme: savedScheme)
        build.onDeviceChange = { [weak self] in self?.refresh() }
        build.onPlatformsChange = { [weak self] in
            self?.repick = true
            self?.refresh()
        }

        mirrorView.onTouch = { [weak self] phase, u, v in
            guard let self, let screen = self.screen else { return }
            let point = SimulatorInput.point(u: u, v: v, on: screen)
            switch phase {
            case .down:
                self.gesture = (point, Date())
            case .move:
                break
            case .up:
                guard let gesture = self.gesture else { return }
                self.gesture = nil
                self.input?.send(SimulatorInput.gesture(
                    from: gesture.start,
                    to: point,
                    duration: Date().timeIntervalSince(gesture.began)))
            }
        }
        mirrorView.onText = { [weak self] text in
            if let command = SimulatorInput.type(text) { self?.input?.send(command) }
        }
        mirrorView.onKey = { [weak self] keyCode in
            guard let self, self.input != nil, let command = SimulatorInput.key(forMacKeyCode: keyCode) else {
                return false
            }
            self.input?.send(command)
            return true
        }
    }

    deinit {
        timer?.invalidate()
        input?.stop()
    }

    // MARK: Lifecycle

    /// Starts mirroring while the panel is on screen.
    func resume() {
        guard !active else { return }
        active = true
        mirrorView.isLive = true
        refresh()
        build.loadSchemes()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Stops redrawing while the panel is off screen.
    func pause() {
        active = false
        mirrorView.isLive = false
        timer?.invalidate()
        timer = nil
        connectInput(to: nil)
    }

    // MARK: Actions

    func pick(_ device: SimulatorDevice) {
        savedName = device.name
        onPick?(device.name)
        show(nil, udid: nil)
        self.device = device
        set(.starting)
        refresh()
    }

    /// Boots the device headless. The panel shows it as soon as its screen comes up.
    func boot() {
        guard let device else { return }
        status = .booting
        bootDeadline = Date().addingTimeInterval(60)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.run("/usr/bin/xcrun", ["simctl", "boot", device.udid])
            DispatchQueue.main.async {
                guard let self else { return }
                // "Unable to boot device in current state: Booted" means it already runs.
                if result.status != 0 && !result.output.contains("current state: Booted") {
                    self.bootDeadline = nil
                    let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.status = .failed("Couldn't boot \(device.name). \(detail)")
                    return
                }
                self.refresh()
            }
        }
    }

    /// Opens the Simulator app on this device.
    func showInSimulator() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iphonesimulator") else {
            status = .failed("Couldn't find the Simulator app. Install Xcode, then try again.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        if let device { configuration.arguments = ["-CurrentDeviceUDID", device.udid] }
        NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }

    var xcodeDocument: URL? { SimulatorDevices.xcodeDocument(in: folder) }

    /// Builds and runs on the device shown, booting it if it is shut down.
    func run() {
        guard let device else { return }
        build.run(on: device)
    }

    /// Builds for the device shown without installing or launching, as Xcode's Build does.
    func buildOnly() {
        guard let device else { return }
        build.run(on: device, launching: false)
    }

    func pressHome() {
        input?.send(SimulatorInput.home)
    }

    func openInXcode() {
        guard let url = xcodeDocument else { return }
        NSWorkspace.shared.open(url)
    }

    /// Turns the picture a quarter turn, for a simulator held in landscape. The simulator
    /// always draws into an upright screen; its rotation is not readable from here.
    func rotate() {
        mirrorView.quarterTurns = (mirrorView.quarterTurns + 1) % 4
    }

    // MARK: Refresh

    /// Works out what the panel can show and shows the screen when it can.
    func refresh() {
        guard active, !refreshing else { return }
        refreshing = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.refreshing = false }
            await self.step()
        }
    }

    @MainActor
    private func step() async {
        // While a screen is showing, only its surface is checked; listing devices is a
        // process launch.
        if !repick, status == .mirroring, let udid = mirroredUDID, let surface = await Self.surface(for: udid) {
            guard active, mirroredUDID == udid else { return }
            show(surface, udid: udid)
            // The screen's size in points changes when the simulator rotates.
            input?.send(SimulatorInput.displays)
            return
        }

        repick = false
        // A Mac-only scheme runs on this Mac and nowhere else.
        let devices = build.macOnly
            ? [SimulatorDevice.mac]
            : (build.supportsMac ? [SimulatorDevice.mac] : []) + (await Self.loadDevices())
        guard active else { return }
        if self.devices != devices { self.devices = devices }

        let picked = SimulatorDevices.pick(
            from: devices,
            saved: savedName,
            projectNames: SimulatorDevices.projectNames(in: folder),
            macOnly: build.macOnly,
            fallBackToBooted: build.platformsKnown)
        if device != picked { device = picked }

        guard let device = picked else {
            show(nil, udid: nil)
            set(build.platformsKnown ? .noDevice : .starting)
            return
        }
        if device.isMac {
            show(nil, udid: nil)
            bootDeadline = nil
            set(.mac)
            return
        }
        if device.isPhysical {
            show(nil, udid: nil)
            bootDeadline = nil
            set(.physical)
            return
        }
        guard device.isBooted else {
            show(nil, udid: nil)
            if !isBooting { set(.shutDown) }
            return
        }
        guard let surface = await Self.surface(for: device.udid) else {
            show(nil, udid: nil)
            if !isBooting { set(.noScreen) }
            return
        }
        guard active, self.device == device else { return }

        bootDeadline = nil
        show(surface, udid: device.udid)
        set(.mirroring)
    }

    private func show(_ surface: IOSurface?, udid: String?) {
        mirroredUDID = udid
        mirrorView.surface = surface
        connectInput(to: active ? udid : nil)
    }

    /// Keeps one `axe serve` running for the device on screen.
    private func connectInput(to udid: String?) {
        if let input, input.udid == udid, input.isRunning { return }
        input?.stop()
        input = nil
        screen = nil
        if let udid, let input = SimulatorInput(udid: udid) {
            input.onScreen = { [weak self, weak input] screen in
                guard let self, self.input === input else { return }
                self.screen = screen
            }
            self.input = input
        }
        let interactive = input != nil
        if self.interactive != interactive { self.interactive = interactive }
    }

    private var isBooting: Bool {
        guard let bootDeadline else { return false }
        if Date() < bootDeadline { return true }
        self.bootDeadline = nil
        return false
    }

    private func set(_ status: Status) {
        if self.status != status { self.status = status }
    }

    // MARK: Simulator service

    /// Xcode's developer folder, from `xcode-select -p`. Read once.
    private static let developerDir: String = {
        let result = run("/usr/bin/xcode-select", ["-p"])
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.status == 0 && !path.isEmpty ? path : "/Applications/Xcode.app/Contents/Developer"
    }()

    private static func surface(for udid: String) async -> IOSurface? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: SimulatorFramebuffer.surface(forUDID: udid, developerDir: developerDir))
            }
        }
    }

    private static func loadDevices() async -> [SimulatorDevice] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let result = run("/usr/bin/xcrun", ["simctl", "list", "devices", "available", "-j"])
                continuation.resume(returning: physicalDevices() + SimulatorDevices.parse(Data(result.output.utf8)))
            }
        }
    }

    private static let physicalLock = NSLock()
    private static var physicalCache: (devices: [SimulatorDevice], read: Date)?

    /// Paired real devices. Asking takes a second or two, so an answer is kept for ten.
    private static func physicalDevices() -> [SimulatorDevice] {
        physicalLock.lock()
        defer { physicalLock.unlock() }
        if let cache = physicalCache, Date().timeIntervalSince(cache.read) < 10 { return cache.devices }

        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("workspace-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = run("/usr/bin/xcrun", ["devicectl", "list", "devices", "--json-output", file.path])
        let devices = (try? Data(contentsOf: file)).map(SimulatorDevices.parsePhysical) ?? []
        physicalCache = (devices, Date())
        return devices
    }

    /// Runs a tool to its end. `mergeErrors` false keeps warnings out of output that gets parsed.
    static func run(
        _ tool: String,
        _ arguments: [String],
        mergeErrors: Bool = true
    ) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = mergeErrors ? pipe : FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(bytes: data, encoding: .utf8) ?? "")
    }
}

/// Shows a simulator's screen surface scaled to fit, with rounded corners. The simulator
/// draws into the surface on its own; this view asks the layer to redraw when it has.
final class SimulatorMirrorView: NSView {
    private let screenLayer = CALayer()
    private var redrawTimer: Timer?
    private var lastSeed: UInt32 = 0

    var surface: IOSurface? {
        didSet {
            guard surface !== oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            screenLayer.contents = surface
            CATransaction.commit()
            lastSeed = surface?.seed ?? 0
            needsLayout = true
            updateTimer()
        }
    }

    /// Whether the view is on screen and should follow the simulator.
    var isLive = false {
        didSet { updateTimer() }
    }

    /// Quarter turns clockwise, for a simulator in landscape.
    var quarterTurns = 0 {
        didSet { needsLayout = true }
    }

    /// A touch on the picture. The point runs 0 to 1 from the picture's top left as shown.
    var onTouch: ((SimulatorInput.TouchPhase, Double, Double) -> Void)?
    /// Text typed while the picture has keyboard focus.
    var onText: ((String) -> Void)?
    /// A key with no text, by macOS key code. Returns whether it was sent.
    var onKey: ((UInt16) -> Bool)?

    /// Where the picture sits in the view.
    private var pictureRect: CGRect = .zero
    private var touching = false
    private var lastMove: TimeInterval = 0
    /// A finger held down on behalf of the scroll wheel, and where it is.
    private var scrollPoint: CGPoint?
    private var scrollEnd: Timer?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        screenLayer.contentsGravity = .resize
        screenLayer.masksToBounds = true
        screenLayer.cornerCurve = .continuous
        layer?.addSublayer(screenLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        redrawTimer?.invalidate()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    private var occlusionObserver: NSObjectProtocol?

    /// Follows the window, so the picture stops redrawing while the window is covered,
    /// minimized or on another desktop.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in self?.updateTimer() }
        }
        updateTimer()
    }

    /// Whether the 60-a-second check for a new frame should run.
    static func shouldRedraw(live: Bool, hasSurface: Bool, windowVisible: Bool) -> Bool {
        live && hasSurface && windowVisible
    }

    override func layout() {
        super.layout()
        guard let surface, surface.width > 0, surface.height > 0 else { return }

        let size = CGSize(width: surface.width, height: surface.height)
        let sideways = quarterTurns % 2 == 1
        let shown = sideways ? CGSize(width: size.height, height: size.width) : size
        let scale = min(bounds.width / shown.width, bounds.height / shown.height)
        guard scale.isFinite, scale > 0 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screenLayer.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        screenLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        screenLayer.cornerRadius = Self.cornerRadius(for: size) * scale
        screenLayer.setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(quarterTurns) * .pi / 2))
        CATransaction.commit()

        pictureRect = CGRect(
            x: bounds.midX - shown.width * scale / 2,
            y: bounds.midY - shown.height * scale / 2,
            width: shown.width * scale,
            height: shown.height * scale)
    }

    // MARK: Input

    override var acceptsFirstResponder: Bool { surface != nil }

    /// A point in the view as 0 to 1 from the picture's top left.
    private func pictureUnit(_ point: CGPoint) -> (u: Double, v: Double)? {
        guard pictureRect.width > 0, pictureRect.height > 0 else { return nil }
        return (
            Double((point.x - pictureRect.minX) / pictureRect.width),
            Double(1 - (point.y - pictureRect.minY) / pictureRect.height))
    }

    private func touch(_ phase: SimulatorInput.TouchPhase, at point: CGPoint) {
        guard let unit = pictureUnit(point) else { return }
        onTouch?(phase, unit.u, unit.v)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard pictureRect.contains(point) else { return }
        endScroll()
        touching = true
        touch(.down, at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        // Sixty moves a second is as many as the simulator draws.
        guard touching, event.timestamp - lastMove >= 1.0 / 60 else { return }
        lastMove = event.timestamp
        touch(.move, at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard touching else { return }
        touching = false
        touch(.up, at: convert(event.locationInWindow, from: nil))
    }

    /// Scrolling drags a finger: it goes down where the pointer is, follows the scroll,
    /// and lifts when the scroll ends. iOS adds its own momentum after the lift.
    override func scrollWheel(with event: NSEvent) {
        guard !touching, event.momentumPhase.isEmpty else { return }
        let start = convert(event.locationInWindow, from: nil)

        if scrollPoint == nil {
            guard pictureRect.contains(start) else { return }
            scrollPoint = start
            touch(.down, at: start)
        }
        guard var point = scrollPoint else { return }

        let precise = event.hasPreciseScrollingDeltas
        point.x += event.scrollingDeltaX * (precise ? 1 : 8)
        // The view's y axis points up; a positive delta moves content, and the finger, down.
        point.y -= event.scrollingDeltaY * (precise ? 1 : 8)
        scrollPoint = point
        touch(.move, at: point)

        scrollEnd?.invalidate()
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            endScroll()
        } else {
            // A mouse wheel sends no end; lift once it goes quiet.
            scrollEnd = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
                self?.endScroll()
            }
        }
    }

    private func endScroll() {
        scrollEnd?.invalidate()
        scrollEnd = nil
        guard let point = scrollPoint else { return }
        scrollPoint = nil
        touch(.up, at: point)
    }

    override func keyDown(with event: NSEvent) {
        // Command shortcuts belong to the app's menus.
        guard !event.modifierFlags.contains(.command) else {
            super.keyDown(with: event)
            return
        }
        if onKey?(event.keyCode) == true { return }
        if let text = event.characters, !text.isEmpty, !event.modifierFlags.contains(.control) {
            onText?(text)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Phones and tablets have rounded screens; the radius follows the short side.
    static func cornerRadius(for size: CGSize) -> CGFloat {
        min(size.width, size.height) * 0.13
    }

    private func updateTimer() {
        let wanted = Self.shouldRedraw(
            live: isLive,
            hasSurface: surface != nil,
            windowVisible: window?.occlusionState.contains(.visible) == true)
        if wanted, redrawTimer == nil {
            // Frames drawn while the timer was off show at once.
            redrawIfChanged()
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.redrawIfChanged() }
            RunLoop.main.add(timer, forMode: .common)
            redrawTimer = timer
        } else if !wanted {
            redrawTimer?.invalidate()
            redrawTimer = nil
        }
    }

    /// The surface's seed goes up each time the simulator draws into it.
    private func redrawIfChanged() {
        guard let surface else { return }
        let seed = surface.seed
        guard seed != lastSeed else { return }
        lastSeed = seed
        // Assigning the same surface again is a no-op, so clear it first. Both happen in
        // one transaction and nothing flickers.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screenLayer.contents = nil
        screenLayer.contents = surface
        CATransaction.commit()
    }
}

/// The workbench panel for an Xcode project: a toolbar over the simulator's screen.
struct WorkbenchSimulatorPanel: View {
    @ObservedObject var model: WorkbenchSimulatorModel
    @ObservedObject var build: WorkbenchBuildModel

    /// Opens the build log in a terminal tab.
    var showLog: (URL) -> Void = { _ in }

    init(model: WorkbenchSimulatorModel, toolbarHeight: CGFloat = 32, showLog: @escaping (URL) -> Void = { _ in }) {
        self.model = model
        self.build = model.build
        self.toolbarHeight = toolbarHeight
        self.showLog = showLog
    }

    /// Height of the titlebar row the toolbar shares.
    var toolbarHeight: CGFloat = 32

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            screen
            if model.device?.isPhysical != true && model.device?.isMac != true {
                Divider()
                simulatorBar
            }
        }
        .onAppear { model.resume() }
        .onDisappear { model.pause() }
    }

    /// Controls that act on the simulator itself sit under its screen.
    private var simulatorBar: some View {
        HStack(spacing: 4) {
            iconButton("house", model.interactive ? "Home" : "Install axe to tap and type here", action: model.pressHome)
                .disabled(model.status != .mirroring || !model.interactive)
            iconButton("rotate.right", "Rotate view", action: model.rotate)
                .disabled(model.status != .mirroring)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 32)
    }

    private var screen: some View {
            ZStack {
                WorkbenchBackdrop()

                MirrorHost(view: model.mirrorView)
                    .padding(16)
                    .opacity(model.status == .mirroring ? 1 : 0)

                if case .failed(let summary, let errors) = build.phase {
                    buildFailure(summary, errors)
                } else if let message, let art = message.art {
                    EmptyStateView(art: art, title: message.text, message: message.hint,
                                   action: message.action, detail: message.detail)
                } else if let message {
                    VStack(spacing: 12) {
                        Text(message.text)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        if let action = message.action {
                            Button(action.title, action: action.run)
                                .buttonStyle(PillButtonStyle())
                        }
                        if let detail = message.detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 320)
                }
            }
    }

    private func buildFailure(_ summary: String, _ errors: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(summary, systemImage: "xmark.octagon.fill")
                .font(.callout.weight(.medium))
            ForEach(errors, id: \.self) { error in
                Text(error)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Show Log") { showLog(build.logURL) }
                Button("Dismiss", action: build.dismissFailure)
            }
            .buttonStyle(PillButtonStyle())
            .padding(.top, 8)
        }
        .padding(16)
        .frame(maxWidth: 360, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: WorkspaceState.railCornerRadius, style: .continuous))
        .padding(16)
    }

    /// Run names the scheme and device, and says why when it can't start.
    private var runHelp: String {
        if model.xcodeDocument == nil { return "No Xcode project in this folder" }
        guard let device = model.device else { return "Pick a simulator or device to run on" }
        return "Run \(build.scheme ?? "the app") on \(device.name)"
    }

    private var busyHelp: String {
        build.phase == .installing ? "Installing…" : "Building \(build.scheme ?? "the app")…"
    }

    private struct Message {
        var text: String
        var action: (title: String, run: () -> Void)?
        var detail: String?
        /// Empty states get a drawing, with `text` as the title and `hint` under it.
        var art: EmptyStateArt?
        var hint: String?
    }

    /// "Built 14:02 · 38 s", under the Mac app's card.
    private var lastBuildText: String? {
        guard let last = build.lastBuild else { return nil }
        let time = last.finished.formatted(date: .omitted, time: .shortened)
        return "Built \(time) · \(Int(last.seconds.rounded())) s"
    }

    private var message: Message? {
        let name = model.device?.name ?? "The simulator"
        switch model.status {
        case .mirroring:
            return nil
        case .starting:
            return Message(text: "Reading the project…")
        case .noDevice:
            return Message(text: "Simulator isn’t running", art: .simulator,
                           hint: "Pick one from the menu above.")
        case .shutDown:
            return Message(text: "\(name) is shut down", action: ("Boot", model.boot), art: .simulator)
        case .booting:
            return Message(text: "Booting \(name)…")
        case .physical:
            if model.device?.isConnected == true {
                return Message(text: "Device connected", art: .phone,
                               hint: "Run installs and opens the app on it.")
            }
            return Message(text: "Device not connected", art: .phoneAway,
                           hint: "Unlock it and bring it near this Mac, or plug it in.")
        case .mac:
            let app = build.scheme ?? "The app"
            if build.phase == .running {
                return Message(
                    text: "\(app) is running in its own window.",
                    action: ("Show app", build.showApp),
                    detail: lastBuildText)
            }
            if build.isBusy { return Message(text: busyHelp, detail: lastBuildText) }
            return Message(text: "Run builds \(app) and opens it in its own window.", detail: lastBuildText)
        case .noScreen:
            return Message(text: "Couldn't read the screen of \(name). Check that Xcode is installed and up to date.")
        case .failed(let text):
            return Message(text: text)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            if build.isBusy {
                BitSpinner(pitch: 5)
                    .frame(width: 24, height: 24)
                    .help(busyHelp)
                    .accessibilityLabel(busyHelp)
            } else {
                iconButton("play.fill", runHelp, action: model.run)
                    .disabled(model.device == nil || model.xcodeDocument == nil)
            }
            iconButton("stop.fill", build.isBusy ? "Stop the build" : "Stop the app", action: build.stop)
                .disabled(!build.canStop)

            Menu {
                if build.schemes.count > 1 {
                    Section("Scheme") {
                        ForEach(build.schemes, id: \.self) { name in
                            Toggle(name, isOn: Binding(
                                get: { build.scheme == name },
                                set: { _ in build.pick(scheme: name) }))
                        }
                    }
                }
                deviceSection("This Mac", model.devices.filter(\.isMac))
                deviceSection("Devices", model.devices.filter(\.isPhysical))
                deviceSection("Running", model.devices.filter(\.isBooted))
                deviceSection("Simulators", simulators.filter { !$0.isBooted })
            } label: {
                Label(model.device?.name ?? "Pick a device",
                      systemImage: model.device?.isMac == true ? "desktopcomputer" : "iphone")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .pillField(height: PillMetrics.height(titlebar: toolbarHeight))
            .help("Simulator or device to run on")

            Spacer(minLength: 0)

            iconButton("macwindow", "Show in Simulator", action: model.showInSimulator)
                .disabled(model.device?.isBooted != true)
            iconButton("hammer", "Open in Xcode", action: model.openInXcode)
                .disabled(model.xcodeDocument == nil)
        }
        .padding(.horizontal, 8)
        .frame(height: toolbarHeight)
        .background(WindowDragArea())
    }

    private var simulators: [SimulatorDevice] { model.devices.filter { !$0.isPhysical && !$0.isMac } }

    @ViewBuilder
    private func deviceSection(_ title: String, _ devices: [SimulatorDevice]) -> some View {
        if !devices.isEmpty {
            Section(title) {
                ForEach(devices) { device in
                    Button(device.isMac
                        ? device.name
                        : device.isPhysical && !device.isConnected
                        ? "\(device.name) · \(device.runtime) · not connected"
                        : "\(device.name) · \(device.runtime)") { model.pick(device) }
                }
            }
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(PillIconButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Hosts the mirror view that outlives the SwiftUI views showing it.
private struct MirrorHost: NSViewRepresentable {
    let view: SimulatorMirrorView

    func makeNSView(context: Context) -> SimulatorMirrorView { view }
    func updateNSView(_ nsView: SimulatorMirrorView, context: Context) {}
}
