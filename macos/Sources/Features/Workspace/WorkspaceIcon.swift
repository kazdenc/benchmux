import AppKit
import SwiftUI

/// The icon a user picked for a workspace: an image copied into the app's icons folder,
/// or a symbol. A color alone recolors the letter tile.
struct WorkspaceIcon: Codable, Equatable {
    /// File name inside `WorkspaceStore.iconsFolder`.
    var imageName: String?
    /// An SF Symbol name.
    var symbol: String?
    /// Index into `WorkspaceIcons.palette`.
    var color: Int?

    init(imageName: String? = nil, symbol: String? = nil, color: Int? = nil) {
        self.imageName = imageName
        self.symbol = symbol
        self.color = color
    }

    /// Lenient like the context: a field this version can't read is dropped.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imageName = try? container.decodeIfPresent(String.self, forKey: .imageName)
        symbol = try? container.decodeIfPresent(String.self, forKey: .symbol)
        color = try? container.decodeIfPresent(Int.self, forKey: .color)
    }
}

enum WorkspaceIcons {
    /// Tile colors, from the system palette so they sit with the rest of the window.
    /// Saved icons store an index, so new colors only ever go on the end.
    static let palette: [Color] = [
        .blue, .purple, .pink, .red, .orange, .yellow, .green, .teal, .indigo, .gray,
        .mint, .cyan, .brown, Color(white: 0.24),
    ]

    /// The colors a name can land on by itself: the original ten, so adding colors
    /// never changes a workspace's default tile.
    private static let defaultColorCount = 10

    /// Symbols offered in the picker, seven to a row: code, infrastructure, devices,
    /// documents, media, business, life, then general marks.
    static let symbols = [
        "terminal", "chevron.left.forwardslash.chevron.right", "hammer", "wrench.and.screwdriver", "ladybug", "gearshape", "cpu",
        "server.rack", "network", "cloud", "lock", "key", "antenna.radiowaves.left.and.right", "cube",
        "iphone", "desktopcomputer", "applewatch", "gamecontroller", "globe", "shippingbox", "puzzlepiece",
        "doc.text", "folder", "book", "pencil", "paintbrush", "photo", "camera",
        "film", "music.note", "mic", "bubble.left", "envelope", "paperplane", "calendar",
        "chart.bar", "cart", "dollarsign.circle", "briefcase", "building.2", "house", "graduationcap",
        "heart", "leaf", "figure.run", "dumbbell", "fork.knife", "cup.and.saucer", "pawprint",
        "flame", "bolt", "star", "sparkles", "lightbulb", "brain", "atom",
    ]

    /// The tile color for a name: the same name always gets the same color.
    static func colorIndex(for name: String) -> Int {
        // FNV-1a, since `hashValue` changes between launches.
        var hash: UInt32 = 2_166_136_261
        for byte in name.lowercased().utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Int(hash % UInt32(defaultColorCount))
    }

    /// The first letter or digit of the name, upper-cased.
    static func monogram(for name: String) -> String {
        guard let first = name.first(where: { $0.isLetter || $0.isNumber }) else { return "?" }
        return String(first).uppercased()
    }

    /// Web icons, most detailed first.
    static let webCandidates = [
        "public/apple-touch-icon.png", "app/apple-icon.png", "src/app/apple-icon.png",
        "app/icon.png", "src/app/icon.png", "public/icon.png", "public/logo.png",
        "public/favicon.svg", "public/favicon.png", "app/icon.svg", "src/app/icon.svg",
        "public/favicon.ico", "app/favicon.ico", "src/app/favicon.ico", "favicon.ico",
        "static/favicon.png", "assets/icon.png",
    ]

    /// The project's own icon: the largest image of an Xcode app icon set within three
    /// folders of the root, else a web app icon or favicon.
    static func projectIcon(in folder: URL, fileManager: FileManager = .default) -> URL? {
        let named = appIconNames(in: folder, fileManager: fileManager)
        if let appIcon = appIconSet(in: folder, named: named, depth: 3, fileManager: fileManager),
           let image = largestImage(inAppIconSet: appIcon, fileManager: fileManager) {
            return image
        }
        for path in webCandidates {
            let url = folder.appendingPathComponent(path)
            if fileManager.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// The icon set names the Xcode project builds with, from
    /// `ASSETCATALOG_COMPILER_APPICON_NAME`. A project may call its set anything.
    static func appIconNames(in folder: URL, fileManager: FileManager = .default) -> Set<String> {
        guard let document = SimulatorDevices.xcodeDocument(in: folder, fileManager: fileManager),
              document.pathExtension == "xcodeproj",
              let data = fileManager.contents(atPath: document.appendingPathComponent("project.pbxproj").path),
              let text = String(bytes: data, encoding: .utf8)
        else { return [] }
        return appIconNames(inProject: text)
    }

    static func appIconNames(inProject text: String) -> Set<String> {
        let key = "ASSETCATALOG_COMPILER_APPICON_NAME = "
        var names: Set<String> = []
        for line in text.split(separator: "\n") {
            guard let range = line.range(of: key) else { continue }
            let value = line[range.upperBound...]
                .trimmingCharacters(in: CharacterSet(charactersIn: " ;\"\r\t"))
            if !value.isEmpty, !value.contains("$") { names.insert(value) }
        }
        return names
    }

    /// The first catalog with an app icon set, walking folders by name. Inside it, a set
    /// the project names wins, then `AppIcon`, then the first by name.
    private static func appIconSet(in folder: URL, named: Set<String>, depth: Int, fileManager: FileManager) -> URL? {
        guard depth >= 0,
              let names = try? fileManager.contentsOfDirectory(atPath: folder.path) else { return nil }
        for name in names.sorted() where name.hasSuffix(".xcassets") {
            let catalog = folder.appendingPathComponent(name)
            let sets = ((try? fileManager.contentsOfDirectory(atPath: catalog.path)) ?? [])
                .filter { $0.hasSuffix(".appiconset") }
                .sorted()
            let pick = sets.first { named.contains(String($0.dropLast(".appiconset".count))) }
                ?? sets.first { $0 == "AppIcon.appiconset" }
                ?? sets.first
            if let pick { return catalog.appendingPathComponent(pick) }
        }
        let skipped = SimulatorDevices.skippedFolders
        for name in names.sorted() where !name.hasPrefix(".") && !skipped.contains(name) && !name.contains(".") {
            let child = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: child.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            if let found = appIconSet(in: child, named: named, depth: depth - 1, fileManager: fileManager) { return found }
        }
        return nil
    }

    /// Reads `Contents.json` and returns the image with the most pixels, preferring the
    /// light one over its dark and tinted variants.
    static func largestImage(inAppIconSet set: URL, fileManager: FileManager = .default) -> URL? {
        struct Contents: Decodable {
            struct Appearance: Decodable {}
            struct Image: Decodable {
                var filename: String?
                var size: String?
                var scale: String?
                var appearances: [Appearance]?
            }
            var images: [Image]
        }
        guard let data = fileManager.contents(atPath: set.appendingPathComponent("Contents.json").path),
              let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return nil }

        func pixels(_ image: Contents.Image) -> Double {
            let points = image.size?.split(separator: "x").first.flatMap { Double($0) } ?? 1024
            let scale = image.scale.flatMap { Double($0.dropLast()) } ?? 1
            return points * scale
        }
        return contents.images
            .filter { $0.filename != nil }
            .sorted {
                let plain0 = $0.appearances?.isEmpty ?? true, plain1 = $1.appearances?.isEmpty ?? true
                return plain0 != plain1 ? plain0 : pixels($0) > pixels($1)
            }
            .map { set.appendingPathComponent($0.filename!) }
            .first { fileManager.fileExists(atPath: $0.path) }
    }

    /// Copies a picked image into the icons folder as a 64-pixel PNG and returns its name.
    static func importImage(from url: URL, into folder: URL, fileManager: FileManager = .default) -> String? {
        guard let image = NSImage(contentsOf: url) else { return nil }
        let size = 64
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        let name = "\(UUID().uuidString).png"
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }
}

/// Project icons found on disk, looked up once per folder off the main thread.
@MainActor
final class WorkspaceIconCache: ObservableObject {
    static let shared = WorkspaceIconCache()

    @Published private var images: [URL: NSImage] = [:]
    private var looked: Set<URL> = []

    func image(for folder: URL) -> NSImage? {
        if !looked.contains(folder) {
            looked.insert(folder)
            Task.detached(priority: .utility) {
                guard let url = WorkspaceIcons.projectIcon(in: folder),
                      let image = NSImage(contentsOf: url) else { return }
                await MainActor.run { self.images[folder] = image }
            }
        }
        return images[folder]
    }

    /// Picked icons by file, read once. An imported icon gets a new file name each time,
    /// so a file's picture never changes.
    private var picked: [URL: NSImage?] = [:]

    func image(atFile url: URL) -> NSImage? {
        if let known = picked[url] { return known }
        let image = NSImage(contentsOf: url)
        picked[url] = .some(image)
        return image
    }
}

/// The 18-point tile in front of a workspace's name.
struct WorkspaceIconView: View {
    let context: WorkspaceContext
    let name: String
    let iconsFolder: URL
    @ObservedObject var cache: WorkspaceIconCache = .shared

    private let size: CGFloat = 18
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 4.5, style: .continuous) }

    var body: some View {
        Group {
            if let imageName = context.icon?.imageName,
               let image = cache.image(atFile: iconsFolder.appendingPathComponent(imageName)) {
                picture(image)
            } else if let symbol = context.icon?.symbol {
                tile { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
            } else if context.icon?.color == nil, let folder = context.folder, let image = cache.image(for: folder) {
                picture(image)
            } else if context.folder == nil, context.icon == nil {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                tile { Text(WorkspaceIcons.monogram(for: name)).font(.system(size: 11, weight: .semibold)) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var tint: Color {
        let index = context.icon?.color ?? WorkspaceIcons.colorIndex(for: name)
        return WorkspaceIcons.palette[index % WorkspaceIcons.palette.count]
    }

    /// A hairline keeps a dark icon from melting into a dark sidebar.
    private func picture(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
    }

    private func tile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        IconTile(shape: shape, tint: tint)
            .overlay(content()
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.5))
    }
}

/// A colored tile with some depth: a top-lit gradient, a lighter rim of the same hue
/// just inside the edge, and a dark hairline with a soft drop shadow outside it.
struct IconTile<S: InsettableShape>: View {
    let shape: S
    let tint: Color

    var body: some View {
        let base = NSColor(tint).usingColorSpace(.deviceRGB) ?? .gray
        let top = Color(nsColor: base.blended(withFraction: 0.2, of: .white) ?? base)
        let bottom = Color(nsColor: base.blended(withFraction: 0.3, of: .black) ?? base)
        let rim = Color(nsColor: base.blended(withFraction: 0.55, of: .white) ?? base)
        shape
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(shape.inset(by: 0.5).strokeBorder(
                LinearGradient(colors: [rim.opacity(0.85), rim.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .overlay(shape.strokeBorder(Color.black.opacity(0.3), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

/// Picks a workspace's icon: the project's own, a symbol, a color, or an image file.
struct WorkspaceIconPicker: View {
    let id: WorkspaceContext.ID
    @ObservedObject var store: WorkspaceStore
    let dismiss: () -> Void

    private var context: WorkspaceContext { store.context(id: id) ?? WorkspaceContext(id: id) }
    private var name: String { store.displayName(of: context) }

    private let columns = Array(repeating: GridItem(.fixed(28), spacing: 6), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                WorkspaceIconView(context: context, name: name, iconsFolder: store.iconsFolder)
                Text(name).font(.headline).lineLimit(1)
            }

            Text("Color").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(WorkspaceIcons.palette.indices, id: \.self) { index in
                    Button {
                        var icon = context.icon ?? WorkspaceIcon()
                        icon.imageName = nil
                        icon.color = index
                        store.setIcon(icon, for: context.id)
                    } label: {
                        IconTile(shape: Circle(), tint: WorkspaceIcons.palette[index])
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.primary, lineWidth: currentColor == index ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .frame(width: 28, height: 28)
                    .accessibilityLabel("Color \(index + 1)")
                }
            }

            Text("Symbol").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(WorkspaceIcons.symbols, id: \.self) { symbol in
                    Button {
                        var icon = context.icon ?? WorkspaceIcon()
                        icon.imageName = nil
                        icon.symbol = symbol
                        if icon.color == nil { icon.color = WorkspaceIcons.colorIndex(for: name) }
                        store.setIcon(icon, for: context.id)
                    } label: {
                        let picked = context.icon?.imageName == nil && context.icon?.symbol == symbol
                        Image(systemName: symbol)
                            .foregroundStyle(picked ? Color.white : Color.primary)
                            .frame(width: 28, height: 28)
                            .background {
                                if picked {
                                    IconTile(shape: RoundedRectangle(cornerRadius: 7, style: .continuous), tint: pickerTint)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(symbol)
                }
            }

            Divider()

            // Labels never truncate: the reset sits as a quiet text button beside the
            // main action, and only when there is a picked icon to undo.
            HStack(spacing: 8) {
                Button(action: chooseImage) {
                    Label("Choose Image…", systemImage: "photo")
                }
                .buttonStyle(PillButtonStyle())
                .fixedSize()
                Spacer(minLength: 0)
                if context.icon != nil {
                    Button("Reset") { store.setIcon(nil, for: context.id) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help("Go back to the project's own icon")
                }
            }
        }
        .padding(14)
        .frame(width: 266)
    }

    private var pickerTint: Color {
        let index = context.icon?.color ?? WorkspaceIcons.colorIndex(for: name)
        return WorkspaceIcons.palette[index % WorkspaceIcons.palette.count]
    }

    private var currentColor: Int? {
        guard context.icon?.imageName == nil else { return nil }
        return context.icon?.color
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.directoryURL = context.folder
        dismiss()
        guard panel.runModal() == .OK, let url = panel.url,
              let imageName = WorkspaceIcons.importImage(from: url, into: store.iconsFolder) else { return }
        store.setIcon(WorkspaceIcon(imageName: imageName), for: context.id)
    }
}
