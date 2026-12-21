import AppKit
import SwiftUI
import WebKit

/// One context's web preview. The window keeps it while other contexts are on screen,
/// so the page and its scroll position survive a switch.
final class WorkbenchWebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView

    /// Text in the address field.
    @Published var address: String = ""
    @Published var width: WorkbenchWidth = .full
    @Published private(set) var currentURL: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var isLoading = false
    @Published private(set) var failure: String?
    /// The page's title, empty while it has none.
    @Published private(set) var title: String = ""
    /// The address that refused the connection, when nothing is running there.
    @Published private(set) var unreachable: String?

    /// Called with each page that finishes loading, to remember it for the context.
    var onLoad: ((URL) -> Void)?

    /// Called with a link that asks for a new window, to open it in a new tab.
    var onNewWindow: ((URL) -> Void)?

    private var observations: [NSKeyValueObservation] = []

    init(url: URL?) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true

        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async {
                    self?.currentURL = webView.url
                    if let url = webView.url { self?.address = url.absoluteString }
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.canGoBack = webView.canGoBack }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.isLoading = webView.isLoading }
            },
            webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.title = webView.title ?? "" }
            },
        ]

        if let url {
            address = url.absoluteString
            load(url)
        }
    }

    /// Loads what the address field holds. Returns false when it is not an address.
    @discardableResult
    func go() -> Bool {
        guard let url = WorkbenchURL.parse(address) else {
            failure = "That doesn't look like an address. Try a port such as 5173."
            return false
        }
        load(url)
        return true
    }

    func load(_ url: URL) {
        failure = nil
        unreachable = nil
        address = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    func reload() {
        failure = nil
        unreachable = nil
        if webView.url == nil, let url = WorkbenchURL.parse(address) {
            load(url)
        } else {
            webView.reload()
        }
    }

    func goBack() {
        webView.goBack()
    }

    func openInBrowser() {
        guard let url = currentURL ?? WorkbenchURL.parse(address) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: WKUIDelegate

    /// A link with `target="_blank"` or `window.open` opens a tab; the page gets no handle to it.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url { onNewWindow?(url) }
        return nil
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        failure = nil
        unreachable = nil
        if let url = webView.url { onLoad?(url) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    private func show(_ error: Error) {
        let error = error as NSError
        // A new load replacing the old one is not a failure.
        guard !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled) else { return }
        if error.domain == NSURLErrorDomain && error.code == NSURLErrorCannotConnectToHost {
            failure = "Nothing is running at \(address). Start the dev server, then reload."
            unreachable = WorkbenchURL.parse(address).map { url in
                url.port.map { "\(url.host ?? "localhost"):\($0)" } ?? (url.host ?? address)
            } ?? address
        } else {
            failure = error.localizedDescription
        }
    }
}

/// The workbench panel: a toolbar over the web preview.
struct WorkbenchWebPanel: View {
    @ObservedObject var model: WorkbenchWebModel

    /// Height of the titlebar row the toolbar shares.
    var toolbarHeight: CGFloat = 32

    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            GeometryReader { geo in
                ZStack {
                    WorkbenchBackdrop()

                    WebViewHost(webView: model.webView)
                        .frame(width: model.width.width(in: geo.size.width))
                        .opacity(model.currentURL == nil ? 0 : 1)

                    if let host = model.unreachable {
                        EmptyStateView(
                            art: .unplugged,
                            title: "\(host) isn’t answering",
                            message: "Start the dev server, then reload.",
                            action: ("Reload", model.reload))
                    } else if let failure = model.failure {
                        EmptyStateView(art: .unplugged, title: "Couldn’t load the page", message: failure)
                    } else if model.currentURL == nil && !model.isLoading {
                        EmptyStateView(
                            art: .preview,
                            title: "Nothing to preview",
                            message: "Type a local address, such as 5173 or localhost:3000.")
                    }
                }
            }
        }
        .onAppear {
            if model.currentURL == nil && model.address.isEmpty { addressFocused = true }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            iconButton("chevron.left", "Back", action: model.goBack)
                .disabled(!model.canGoBack)
            iconButton(model.isLoading ? "xmark" : "arrow.clockwise", model.isLoading ? "Stop" : "Reload") {
                if model.isLoading { model.webView.stopLoading() } else { model.reload() }
            }

            TextField("Address", text: $model.address)
                .textFieldStyle(.plain)
                .focused($addressFocused)
                .onSubmit { model.go() }
                .pillField(height: PillMetrics.height(titlebar: toolbarHeight), focused: addressFocused)

            Menu {
                Picker("Width", selection: $model.width) {
                    ForEach(WorkbenchWidth.allCases) { width in
                        Label(width.title, systemImage: width.symbol).tag(width)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: model.width.symbol)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: PillMetrics.height, height: PillMetrics.height)
            .help("Preview width")
            .accessibilityLabel("Preview width")

            iconButton("safari", "Open in browser", action: model.openInBrowser)
                .disabled(model.currentURL == nil)
        }
        .padding(.horizontal, 8)
        .frame(height: toolbarHeight)
        .background(WindowDragArea())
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

/// Hosts a web view that outlives the SwiftUI views showing it.
private struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
