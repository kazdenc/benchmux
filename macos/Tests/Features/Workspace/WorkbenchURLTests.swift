import Foundation
import Testing
@testable import Ghostty

struct WorkbenchURLTests {
    @Test(arguments: [
        ("5173", "http://localhost:5173"),
        (":3000", "http://localhost:3000"),
        ("localhost:5173", "http://localhost:5173"),
        ("localhost:5173/app?x=1", "http://localhost:5173/app?x=1"),
        ("127.0.0.1:8080", "http://127.0.0.1:8080"),
        ("192.168.1.20:5173", "http://192.168.1.20:5173"),
        ("myapp.local", "http://myapp.local"),
        ("example.com", "https://example.com"),
        ("http://example.com/a", "http://example.com/a"),
        ("https://localhost:5173", "https://localhost:5173"),
        ("  localhost:5173  ", "http://localhost:5173"),
    ])
    func parses(input: String, expected: String) {
        #expect(WorkbenchURL.parse(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "hello world", "notahost", "70000", "ftp://example.com"])
    func rejects(input: String) {
        #expect(WorkbenchURL.parse(input) == nil)
    }

    @Test func privateRangesAreLocal() {
        #expect(WorkbenchURL.isLocal("10.0.0.5"))
        #expect(WorkbenchURL.isLocal("172.20.1.1"))
        #expect(!WorkbenchURL.isLocal("172.32.1.1"))
        #expect(!WorkbenchURL.isLocal("8.8.8.8"))
    }

    @Test func presetsNeverOverflow() {
        #expect(WorkbenchWidth.phone.width(in: 1000) == 390)
        #expect(WorkbenchWidth.phone.width(in: 300) == 300)
        #expect(WorkbenchWidth.tablet.width(in: 600) == 600)
        #expect(WorkbenchWidth.full.width(in: 640) == 640)
    }

    @Test(arguments: [
        // Vite
        ("  VITE v7.1.0  ready in 312 ms\n\n  ➜  Local:   http://localhost:5173/\n  ➜  Network: http://192.168.1.20:5173/\n  ➜  press h + enter to show help", "http://localhost:5173/"),
        // Next.js
        ("   ▲ Next.js 16.0.1\n   - Local:        http://localhost:3000\n   - Network:      http://10.0.0.4:3000", "http://localhost:3000"),
        // Wrangler
        ("⎔ Starting local server...\n[wrangler:info] Ready on http://localhost:8787", "http://localhost:8787"),
        // Python's http.server binds everywhere.
        ("Serving HTTP on 0.0.0.0 port 8000 (http://0.0.0.0:8000/) ...", "http://localhost:8000/"),
        ("Server running at http://127.0.0.1:4000/docs.", "http://127.0.0.1:4000/docs"),
        ("open <http://localhost:4321/> in a browser", "http://localhost:4321/"),
        ("only on the network: http://192.168.1.20:5173/", "http://192.168.1.20:5173/"),
        // The newest server on screen wins.
        ("Local: http://localhost:5173/\nPort 5173 is in use, trying another one...\nLocal: http://localhost:5174/", "http://localhost:5174/"),
    ])
    func findsTheDevServer(output: String, expected: String) {
        #expect(WorkbenchURL.devServer(in: output)?.absoluteString == expected)
    }

    @Test func addressesOffThisNetworkAreNotDevServers() {
        #expect(WorkbenchURL.devServer(in: "Docs: https://vite.dev/guide and https://example.com") == nil)
        #expect(WorkbenchURL.devServer(in: "zsh: command not found: pnpm") == nil)
        #expect(WorkbenchURL.devServer(in: "") == nil)
    }

    @Test func aDevServerFillsAnEmptyOrFailedPreviewOnly() {
        #expect(WorkbenchURL.shouldAdoptDevServer(address: "", failed: false))
        #expect(WorkbenchURL.shouldAdoptDevServer(address: "http://localhost:5173/", failed: true))
        #expect(!WorkbenchURL.shouldAdoptDevServer(address: "http://localhost:5173/", failed: false))
    }
}
