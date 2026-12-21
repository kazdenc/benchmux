import AppKit
import SwiftUI

/// The Shortcuts tab: every menu shortcut, read from the live menu bar so Ghostty keybinds show as configured.
struct ShortcutsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var groups: [ShortcutGroup] = []
    @State private var query = ""

    var body: some View {
        Form {
            SettingsSearchField(text: $query, prompt: "Search shortcuts")
            ForEach(filtered) { group in
                Section(group.menu) {
                    ForEach(group.rows) { row in
                        LabeledContent(row.title) {
                            Text(row.keys.joined(separator: ", "))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if filtered.isEmpty {
                Text("No matching shortcuts").foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Change a shortcut") {
                    Button("Open Ghostty config") { model.openUserConfig() }
                }
            } footer: {
                Text("Add a keybind line, such as keybind = cmd+shift+t=new_tab. Saving the file applies it.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsWindowController.contentWidth, height: 560)
        .onAppear { groups = ShortcutGroup.fromMainMenu() }
    }

    private var filtered: [ShortcutGroup] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return groups }
        return groups.compactMap { group in
            let rows = group.rows.filter { row in
                row.title.lowercased().contains(needle)
                    || group.menu.lowercased().contains(needle)
                    || row.keys.contains { $0.lowercased().contains(needle) }
            }
            return rows.isEmpty ? nil : ShortcutGroup(menu: group.menu, rows: rows)
        }
    }
}

struct ShortcutRow: Identifiable, Equatable {
    let title: String
    var keys: [String]
    var id: String { title }
}

struct ShortcutGroup: Identifiable, Equatable {
    let menu: String
    var rows: [ShortcutRow]
    var id: String { menu }

    /// One group per top-level menu. Items sharing a title (such as an alternate) share a row.
    @MainActor
    static func fromMainMenu() -> [ShortcutGroup] {
        guard let bar = NSApp.mainMenu else { return [] }
        return bar.items.compactMap { top in
            guard let submenu = top.submenu else { return nil }
            var rows: [ShortcutRow] = []
            collect(submenu, into: &rows)
            return rows.isEmpty ? nil : ShortcutGroup(menu: top.title, rows: rows)
        }
    }

    private static func collect(_ menu: NSMenu, into rows: inout [ShortcutRow]) {
        for item in menu.items where !item.isSeparatorItem && !item.isHidden {
            if let submenu = item.submenu {
                collect(submenu, into: &rows)
                continue
            }
            guard let keys = ShortcutFormat.string(for: item) else { continue }
            if let index = rows.firstIndex(where: { $0.title == item.title }) {
                if !rows[index].keys.contains(keys) { rows[index].keys.append(keys) }
            } else {
                rows.append(ShortcutRow(title: item.title, keys: [keys]))
            }
        }
    }
}

/// Renders a menu item's key equivalent the way the menu bar does: ⌃⌥⇧⌘ then the key.
enum ShortcutFormat {
    static func string(for item: NSMenuItem) -> String? {
        let equivalent = item.keyEquivalent
        guard !equivalent.isEmpty else { return nil }
        var modifiers = item.keyEquivalentModifierMask
        // An uppercase letter means Shift even when the mask leaves it out.
        if equivalent.count == 1, equivalent != equivalent.lowercased() {
            modifiers.insert(.shift)
        }
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result + key(equivalent)
    }

    static func key(_ equivalent: String) -> String {
        guard let scalar = equivalent.unicodeScalars.first, equivalent.unicodeScalars.count == 1 else {
            return equivalent.uppercased()
        }
        switch Int(scalar.value) {
        case 0x0D, 0x03: return "↩"
        case 0x1B: return "⎋"
        case 0x09: return "⇥"
        case 0x08, 0x7F: return "⌫"
        case 0x20: return "Space"
        case NSUpArrowFunctionKey: return "↑"
        case NSDownArrowFunctionKey: return "↓"
        case NSLeftArrowFunctionKey: return "←"
        case NSRightArrowFunctionKey: return "→"
        case NSDeleteFunctionKey: return "⌦"
        case NSHomeFunctionKey: return "↖"
        case NSEndFunctionKey: return "↘"
        case NSPageUpFunctionKey: return "⇞"
        case NSPageDownFunctionKey: return "⇟"
        case NSF1FunctionKey...NSF35FunctionKey:
            return "F\(Int(scalar.value) - NSF1FunctionKey + 1)"
        default: return equivalent.uppercased()
        }
    }
}
