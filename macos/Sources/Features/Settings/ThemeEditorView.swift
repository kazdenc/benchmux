import SwiftUI

/// The sheet for making or changing a custom theme. Every color change shows in the
/// terminal as it's made; Cancel puts the previous theme back.
struct ThemeEditorView: View {
    @ObservedObject var editor: ThemeEditorState
    let model: SettingsModel
    let dismiss: () -> Void
    @State private var saveError: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $editor.name)
                    if let problem = editor.nameProblem, !editor.name.isEmpty {
                        Text(problem).font(.callout).foregroundStyle(.red)
                    }
                    if let based = editor.draft.basedOn {
                        LabeledContent("Based on", value: based)
                    }
                }

                Section {
                    LabeledContent("Base") {
                        HStack(spacing: 16) {
                            well("Background", key: "background")
                            well("Foreground", key: "foreground")
                        }
                    }
                    LabeledContent("Cursor") {
                        HStack(spacing: 16) {
                            well("Cursor", key: "cursor-color")
                            well("Text under cursor", key: "cursor-text")
                        }
                    }
                    LabeledContent("Selection") {
                        HStack(spacing: 16) {
                            well("Selection", key: "selection-background")
                            well("Selected text", key: "selection-foreground")
                        }
                    }
                    LabeledContent("Normal") { paletteRow(0..<8) }
                    LabeledContent("Bright") { paletteRow(8..<16) }
                } footer: {
                    Text("Changes show in your terminals as you make them.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ThemeSample(draft: editor.draft)
                        .listRowInsets(EdgeInsets())
                }
            }
            .formStyle(.grouped)

            HStack {
                if let saveError {
                    Text(saveError).font(.callout).foregroundStyle(.red).lineLimit(2)
                }
                Spacer()
                Button("Cancel") {
                    model.cancelEditing(editor)
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(editor.nameProblem != nil)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(width: 480)
        .interactiveDismissDisabled()
    }

    private func save() {
        do {
            try model.saveEditing(editor)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func well(_ label: String, key: String) -> some View {
        ColorPicker(label, selection: Binding(
            get: { Color(nsColor: NSColor(themeHex: editor.draft.color(key)) ?? .black) },
            set: { editor.draft.setColor(key, NSColor($0).themeHex) }
        ), supportsOpacity: false)
        .labelsHidden()
        .help(label)
    }

    private func paletteRow(_ range: Range<Int>) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(range), id: \.self) { index in
                ColorPicker("Color \(index)", selection: Binding(
                    get: { Color(nsColor: NSColor(themeHex: editor.draft.paletteColor(index)) ?? .black) },
                    set: { editor.draft.setPalette(index, NSColor($0).themeHex) }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Color \(index)")
            }
        }
    }
}

/// A few lines of fake terminal output drawn in the draft's colors.
private struct ThemeSample: View {
    let draft: ThemeDraft

    private func color(_ hex: String) -> Color { Color(nsColor: NSColor(themeHex: hex) ?? .gray) }
    private func palette(_ index: Int) -> Color { color(draft.paletteColor(index)) }

    var body: some View {
        let fg = color(draft.color("foreground"))
        VStack(alignment: .leading, spacing: 2) {
            (Text("~/Lab ").foregroundColor(palette(4)) + Text("% ").foregroundColor(fg)
                + Text("git status").foregroundColor(fg))
            (Text("modified: ").foregroundColor(palette(1)) + Text("Sources/App.swift").foregroundColor(fg))
            (Text("new file: ").foregroundColor(palette(2)) + Text("Tests/AppTests.swift").foregroundColor(fg))
            HStack(spacing: 0) {
                Text("~/Lab ").foregroundColor(palette(4))
                Text("% ").foregroundColor(fg)
                Text("selected")
                    .foregroundColor(color(draft.color("selection-foreground")))
                    .background(color(draft.color("selection-background")))
                Text(" ")
                Text(" ")
                    .background(color(draft.color("cursor-color")))
            }
            HStack(spacing: 6) {
                ForEach(0..<16) { index in
                    RoundedRectangle(cornerRadius: 2).fill(palette(index)).frame(width: 14, height: 10)
                }
            }
            .padding(.top, 6)
        }
        .font(.system(size: 12, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color(draft.color("background")))
    }
}
