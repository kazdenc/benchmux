import SwiftUI

/// The General tab: where the config files live.
struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section {
                FileRow(title: "Ghostty config", path: model.userConfigPath) {
                    Button("Open") { model.openUserConfig() }
                }
                if let url = model.overridesURL {
                    FileRow(title: "Bench settings", path: url.path) {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .disabled(!model.overridesFileExists)
                    }
                }
            } footer: {
                Text("Settings made here override the same keys in your Ghostty config.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            Section {
                HStack {
                    Spacer()
                    Button("Reset all settings…") { confirmingReset = true }
                        .disabled(!model.hasOwnedOverrides)
                }
            }
            .confirmationDialog("Reset all settings?", isPresented: $confirmingReset) {
                Button("Reset all", role: .destructive) { model.resetAll() }
            } message: {
                Text("Your Ghostty config applies again. Custom themes are kept.")
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsWindowController.contentWidth)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A config file: its name over its path, with one action on the trailing edge.
private struct FileRow<Action: View>: View {
    let title: String
    let path: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        LabeledContent {
            action()
        } label: {
            Text(title)
            Text((path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}
/// A form row with a Reset link that shows while Bench overrides `keys`.
struct OverridableRow<Content: View>: View {
    @ObservedObject var model: SettingsModel
    let label: String
    let keys: [String]
    @ViewBuilder let content: () -> Content

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                if keys.contains(where: model.isOverridden) {
                    Button {
                        for key in keys { model.set(key, nil) }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Use the value from your Ghostty config")
                    .accessibilityLabel("Reset \(label)")
                }
                content()
            }
        }
    }
}

/// The Appearance tab: theme and window.
struct AppearanceSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            ThemeSection(model: model)
            Section("Window") {
                OverridableRow(model: model, label: "Opacity", keys: ["background-opacity"]) {
                    Slider(value: opacity, in: 0.3...1)
                        .frame(width: 180)
                    Text(opacity.wrappedValue, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
                OverridableRow(model: model, label: "Background", keys: ["background-blur"]) {
                    Picker("Background", selection: blur) {
                        ForEach(WindowBlur.available) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(opacity.wrappedValue >= 1)
                    .help(opacity.wrappedValue >= 1 ? "Blur shows when opacity is below 100%." : "")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsWindowController.contentWidth)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.overrides) { _ in draggedOpacity = nil }
    }

    // The slider tracks its own value while dragging; the config catches up after a pause.
    @State private var draggedOpacity: Double?

    private var opacity: Binding<Double> {
        Binding(
            get: { draggedOpacity ?? model.config.backgroundOpacity },
            set: {
                draggedOpacity = $0
                model.setSoon("background-opacity", SettingsValues.opacityValue($0))
            })
    }

    private var blur: Binding<WindowBlur> {
        Binding(
            get: { WindowBlur(configValue: model.writtenValue("background-blur")) },
            set: { model.set("background-blur", $0.configValue) })
    }
}

/// The Text tab: font, spacing and cursor.
struct TextSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var draggedLineHeight: Double?

    private static let builtInFont = ""

    var body: some View {
        Form {
            Section("Font") {
                OverridableRow(model: model, label: "Family", keys: ["font-family"]) {
                    Picker("Family", selection: family) {
                        Text("Built-in (JetBrains Mono)").tag(Self.builtInFont)
                        if !model.fontFamilies.isEmpty { Divider() }
                        ForEach(familyChoices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                OverridableRow(model: model, label: "Size", keys: ["font-size"]) {
                    Text("\(fontSize.wrappedValue.formatted()) pt")
                        .monospacedDigit()
                    Stepper("Size", value: fontSize, in: SettingsModel.fontSizeRange, step: 1)
                        .labelsHidden()
                }
                OverridableRow(model: model, label: "Line height", keys: ["adjust-cell-height"]) {
                    if let percent = lineHeight {
                        Slider(value: percentBinding(percent), in: -20...60)
                            .frame(width: 180)
                        Text("\(Int(draggedLineHeight ?? Double(percent)))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    } else {
                        Text("Set in pixels in your config").foregroundStyle(.secondary)
                    }
                }
            }
            Section("Cursor") {
                OverridableRow(model: model, label: "Shape", keys: ["cursor-style"]) {
                    Picker("Shape", selection: cursorShape) {
                        ForEach(CursorShape.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                OverridableRow(model: model, label: "Blink", keys: ["cursor-style-blink"]) {
                    Toggle("Blink", isOn: blink)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsWindowController.contentWidth)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.loadFontFamilies() }
        .onChange(of: model.overrides) { _ in draggedLineHeight = nil }
    }

    private var currentFamily: String {
        SettingsValues.fontFamily(model.writtenValue("font-family")) ?? Self.builtInFont
    }

    /// Installed monospaced families, plus the configured one if it isn't among them.
    private var familyChoices: [String] {
        let current = currentFamily
        guard current != Self.builtInFont, !model.fontFamilies.contains(current) else { return model.fontFamilies }
        return [current] + model.fontFamilies
    }

    private var family: Binding<String> {
        Binding(
            get: { currentFamily },
            set: { model.set("font-family", $0 == Self.builtInFont ? "\"\"" : "\"\($0)\"") })
    }

    private var fontSize: Binding<Double> {
        Binding(get: { model.fontSize }, set: { model.fontSize = $0 })
    }

    private var lineHeight: Int? { SettingsValues.lineHeightPercent(model.writtenValue("adjust-cell-height")) }

    private func percentBinding(_ percent: Int) -> Binding<Double> {
        Binding(
            get: { draggedLineHeight ?? Double(percent) },
            set: {
                // Snaps to 5% steps without the tick marks a stepped slider draws.
                let snapped = ($0 / 5).rounded() * 5
                draggedLineHeight = snapped
                model.setSoon("adjust-cell-height", SettingsValues.lineHeightValue(Int(snapped)) ?? "0%")
            })
    }

    private var cursorShape: Binding<CursorShape> {
        Binding(
            get: { CursorShape(configValue: model.writtenValue("cursor-style")) },
            set: { model.set("cursor-style", $0.rawValue) })
    }

    private var blink: Binding<Bool> {
        Binding(
            get: { SettingsValues.bool(model.writtenValue("cursor-style-blink")) ?? true },
            set: { model.set("cursor-style-blink", $0 ? "true" : "false") })
    }
}
