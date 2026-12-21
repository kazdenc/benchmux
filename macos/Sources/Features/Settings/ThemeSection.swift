import SwiftUI

/// Which themes the grid shows: the featured short list, or every theme of a tone.
enum ThemeFilter: String, CaseIterable, Identifiable {
    case featured, dark, light, all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .featured: "Featured"
        case .dark: "Dark"
        case .light: "Light"
        case .all: "All"
        }
    }

    func includes(_ theme: ThemeInfo) -> Bool {
        switch self {
        case .featured, .all: true
        case .dark: !theme.isLight
        case .light: theme.isLight
        }
    }

    static func matching(_ slot: ThemeSlot) -> ThemeFilter { slot == .light ? .light : .dark }
}

/// The Theme section of the Appearance tab: light and dark choice, search, filter and the grid.
struct ThemeSection: View {
    @ObservedObject var model: SettingsModel
    @State private var slot: ThemeSlot = .current
    @State private var query = ""
    @State private var filter: ThemeFilter = .featured
    @State private var editor: ThemeEditorState?
    @State private var deleting: ThemeInfo?

    private var choice: ThemeChoice? { model.themeChoice }
    private var selectedName: String? { choice?.name(for: slot) }
    private var selectedTheme: ThemeInfo? { model.themes.first { $0.name == selectedName } }

    /// The featured short list, or every theme when a tone is picked or a search is typed.
    private var visibleThemes: [ThemeInfo] {
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let base = filter == .featured && !searching
            ? ThemeCatalog.featured(model.themes, selected: selectedName)
            : model.themes
        return ThemeCatalog.filter(base, query: query).filter(filter.includes)
    }

    var body: some View {
        Section {
            OverridableRow(model: model, label: "Light and dark", keys: ["theme"]) {
                Picker("Light and dark", selection: splitBinding) {
                    Text("Same theme").tag(false)
                    Text("Separate themes").tag(true)
                }
                .labelsHidden()
                .fixedSize()
                .disabled(choice == nil)
            }

            if choice?.isSplit == true {
                Picker("Editing", selection: $slot) {
                    ForEach(ThemeSlot.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: slot) { filter = .matching($0) }
            }

            HStack(spacing: 8) {
                SettingsSearchField(
                    text: $query,
                    prompt: "Search \(model.themes.count.formatted()) themes",
                    onArrow: { step(by: $0 ? themeGridColumns : -themeGridColumns) })
                Picker("Show", selection: $filter) {
                    ForEach(ThemeFilter.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            ThemeGrid(
                themes: visibleThemes,
                selectedName: selectedName,
                isLoading: model.themes.isEmpty,
                onPick: { model.applyTheme($0.name, to: slot) },
                onStep: step(by:),
                menu: { theme in
                    if theme.isCustom {
                        Button("Edit…") { edit(theme, asCopy: false) }
                    }
                    Button("Duplicate…") { edit(theme, asCopy: true) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([theme.url]) }
                    if theme.isCustom {
                        Divider()
                        Button("Delete…") { deleting = theme }
                    }
                })
            .frame(height: 340)
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Theme")
        } footer: {
            HStack {
                Spacer()
                Button("Duplicate…") { if let selectedTheme { edit(selectedTheme, asCopy: true) } }
                    .disabled(selectedTheme == nil)
            }
        }
        .sheet(item: $editor) { editor in
            ThemeEditorView(editor: editor, model: model) { self.editor = nil }
        }
        .confirmationDialog(
            "Delete \"\(deleting?.name ?? "")\"?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { theme in
            Button("Delete", role: .destructive) { model.deleteCustomTheme(theme) }
        } message: { _ in
            Text("This deletes the theme file and can't be undone.")
        }
    }

    /// Arrow keys, from the search field or the grid, apply the theme `offset` places away.
    private func step(by offset: Int) {
        guard let next = ThemeCatalog.neighbor(of: selectedName, in: visibleThemes, offset: offset) else { return }
        model.applyTheme(next.name, to: slot)
    }

    private func edit(_ theme: ThemeInfo, asCopy: Bool) {
        editor = model.beginEditing(theme, asCopy: asCopy, slot: slot)
    }

    private var splitBinding: Binding<Bool> {
        Binding(
            get: { choice?.isSplit ?? false },
            set: { split in
                model.setThemeSplit(split, keep: slot)
                if split {
                    slot = .current
                    filter = .matching(slot)
                }
            })
    }
}

/// A search field backed by AppKit, so it gets the system look and Escape-to-clear.
/// Up and Down go to `onArrow` so a list can be walked without leaving the field.
struct SettingsSearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    var onArrow: (_ down: Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = prompt
        context.coordinator.onArrow = onArrow
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, onArrow: onArrow) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let text: Binding<String>
        var onArrow: (_ down: Bool) -> Void
        init(text: Binding<String>, onArrow: @escaping (_ down: Bool) -> Void) {
            self.text = text
            self.onArrow = onArrow
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): onArrow(true); return true
            case #selector(NSResponder.moveUp(_:)): onArrow(false); return true
            default: return false
            }
        }
    }
}

/// Tiles per row; Up and Down move by this many.
private let themeGridColumns = 3

/// The scrolling grid of theme tiles. Opens scrolled to the selected theme.
private struct ThemeGrid<Menu: View>: View {
    let themes: [ThemeInfo]
    let selectedName: String?
    let isLoading: Bool
    let onPick: (ThemeInfo) -> Void
    let onStep: (_ offset: Int) -> Void
    @ViewBuilder let menu: (ThemeInfo) -> Menu

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: themeGridColumns)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(themes) { theme in
                        ThemeTile(theme: theme, isSelected: theme.name == selectedName)
                            .contentShape(Rectangle())
                            .onTapGesture { onPick(theme) }
                            .contextMenu { menu(theme) }
                            .id(theme.name)
                    }
                }
                .padding(12)
            }
            .overlay {
                if isLoading {
                    BitSpinner(pitch: 6)
                        .accessibilityLabel("Loading themes")
                } else if themes.isEmpty {
                    Text("No matching themes").foregroundStyle(.secondary)
                }
            }
            .focusable()
            .onMoveCommand { direction in
                switch direction {
                case .left: onStep(-1)
                case .right: onStep(1)
                case .up: onStep(-themeGridColumns)
                case .down: onStep(themeGridColumns)
                @unknown default: break
                }
            }
            .onAppear { scrollToSelection(proxy, animated: false) }
            .onChange(of: isLoading) { _ in scrollToSelection(proxy, animated: false) }
            .onChange(of: selectedName) { _ in scrollToSelection(proxy, animated: true) }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let selectedName, themes.contains(where: { $0.name == selectedName }) else { return }
        // Deferred one turn so a freshly loaded grid has laid out its tiles.
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(selectedName, anchor: nil) }
            } else {
                proxy.scrollTo(selectedName, anchor: .center)
            }
        }
    }
}

/// One theme: a small terminal window drawn in its colors, with the name underneath.
private struct ThemeTile: View {
    let theme: ThemeInfo
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TerminalMock(theme: theme)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.35 : 0.12),
                            lineWidth: isSelected ? 2 : 1))

            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
                Text(theme.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if theme.isCustom {
                    Text("Custom")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
        .onHover { isHovered = $0 }
        .help(theme.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A few lines of a shell session in a theme's colors: prompt, a listing, test output
/// and a cursor, so the palette reads the way it will in use.
private struct TerminalMock: View {
    let theme: ThemeInfo

    private var fg: Color { Color(nsColor: theme.foreground) }
    private func ansi(_ index: Int) -> Color { Color(nsColor: theme.palette[index]) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                ForEach(0..<3) { _ in
                    Circle().fill(fg.opacity(0.22)).frame(width: 6, height: 6)
                }
            }
            .padding(.bottom, 4)

            Group {
                Text("~/bench").foregroundColor(ansi(4))
                    + Text(" main").foregroundColor(ansi(5))
                    + Text(" $ ls").foregroundColor(fg)
                Text("Sources").foregroundColor(ansi(4))
                    + Text(" notes.md ").foregroundColor(fg)
                    + Text("run.sh").foregroundColor(ansi(2))
                Text("✓ 42 passed").foregroundColor(ansi(2))
                    + Text(" 1 failed").foregroundColor(ansi(1))
                HStack(spacing: 3) {
                    Text("$").foregroundColor(fg)
                    Rectangle().fill(fg.opacity(0.8)).frame(width: 5, height: 9)
                }
            }
            .lineLimit(1)
        }
        .font(.system(size: 9, design: .monospaced))
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: theme.background), in: RoundedRectangle(cornerRadius: 7))
    }
}
