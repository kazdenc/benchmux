import Foundation

/// Turns what the user types in the workbench address field into a URL. Dev servers are
/// the common case, so a bare port or a local host gets `http`; other hosts get `https`.
enum WorkbenchURL {
    static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }

        // A bare port: "5173" or ":5173".
        let port = trimmed.hasPrefix(":") ? String(trimmed.dropFirst()) : trimmed
        if let number = Int(port), (1...65535).contains(number) {
            return URL(string: "http://localhost:\(number)")
        }

        if let scheme = URLComponents(string: trimmed)?.scheme?.lowercased(),
           ["http", "https", "file"].contains(scheme),
           trimmed.contains("://") {
            return URL(string: trimmed)
        }

        guard let components = URLComponents(string: "http://" + trimmed),
              let host = components.host, !host.isEmpty else { return nil }
        guard isLocal(host) || host.contains(".") else { return nil }

        let scheme = isLocal(host) ? "http" : "https"
        return URL(string: "\(scheme)://\(trimmed)")
    }

    /// Whether a link clicked in a terminal opens in the preview: web pages do, while mail,
    /// files and other schemes go to the app the system picks.
    static func opensInPreview(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), url.host?.isEmpty == false else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The address a dev server printed in terminal text, such as Vite's
    /// "Local: http://localhost:5173/". The last address on this Mac wins over one on the
    /// network, which the same server prints for other devices. Addresses elsewhere on
    /// the internet are ignored.
    static func devServer(in text: String) -> URL? {
        var loopback: URL?
        var network: URL?
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            guard let start = word.range(of: "http://") ?? word.range(of: "https://") else { continue }
            var candidate = String(word[start.lowerBound...])
            // Cut what follows the address in prose or markup, then trailing punctuation.
            if let end = candidate.firstIndex(where: { "\"'<>)]|`".contains($0) }) {
                candidate = String(candidate[..<end])
            }
            while let last = candidate.last, ".,;:!".contains(last) { candidate.removeLast() }

            guard var components = URLComponents(string: candidate), let host = components.host else { continue }
            // A server bound to every address answers on this Mac.
            let everywhere = host == "0.0.0.0" || host == "::" || host == "[::]"
            if everywhere { components.host = "localhost" }
            guard everywhere || isLocal(host), let url = components.url else { continue }

            if everywhere || isLoopback(host) { loopback = url } else { network = url }
        }
        return loopback ?? network
    }

    /// Whether the preview should load an address a dev server just printed: when it shows
    /// nothing, or when what it tried to show didn't load. A page that is up stays.
    static func shouldAdoptDevServer(address: String, failed: Bool) -> Bool {
        address.trimmingCharacters(in: .whitespaces).isEmpty || failed
    }

    static func isLoopback(_ host: String) -> Bool {
        let host = host.lowercased()
        return host == "localhost" || host.hasSuffix(".localhost") || host == "::1" || host == "[::1]"
            || host.hasPrefix("127.")
    }

    /// Loopback, `.local` names and private network addresses, where dev servers run.
    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased()
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return true }
        if host == "::1" || host == "[::1]" { return true }

        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch (parts[0], parts[1]) {
        case (127, _), (10, _), (192, 168): return true
        case (172, 16...31): return true
        default: return false
        }
    }
}

/// Width the web preview is laid out at.
enum WorkbenchWidth: String, CaseIterable, Identifiable {
    case phone
    case tablet
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .phone: return "Phone"
        case .tablet: return "Tablet"
        case .full: return "Full width"
        }
    }

    var symbol: String {
        switch self {
        case .phone: return "iphone"
        case .tablet: return "ipad"
        case .full: return "rectangle"
        }
    }

    /// The preview's width inside a panel of the given width. Presets never overflow it.
    func width(in available: CGFloat) -> CGFloat {
        switch self {
        case .phone: return min(390, available)
        case .tablet: return min(820, available)
        case .full: return available
        }
    }
}
