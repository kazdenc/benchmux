import AppKit
import Combine

/// One open theme editor: the draft, its name and what to restore on cancel.
@MainActor
final class ThemeEditorState: ObservableObject, Identifiable {
    let id = UUID()
    @Published var draft: ThemeDraft { didSet { schedulePreview() } }
    @Published var name: String
    /// The custom theme being edited, or nil for a new copy.
    let originalName: String?
    let slot: ThemeSlot
    /// Bench's `theme` value before editing began; nil when Bench set none.
    let savedThemeValue: String?
    fileprivate weak var model: SettingsModel?
    private var pending: DispatchWorkItem?

    fileprivate init(draft: ThemeDraft, name: String, originalName: String?, slot: ThemeSlot,
                     savedThemeValue: String?, model: SettingsModel) {
        self.draft = draft
        self.name = name
        self.originalName = originalName
        self.slot = slot
        self.savedThemeValue = savedThemeValue
        self.model = model
    }

    var nameProblem: String? {
        ThemeDraft.nameProblem(name, themes: model?.themes ?? [], editing: originalName)
    }

    /// Color picks arrive continuously while a well is dragged; the terminal follows
    /// after a short pause so reloads don't pile up.
    private func schedulePreview() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.model?.preview(self)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    fileprivate func cancelPendingPreview() { pending?.cancel() }
}

extension SettingsModel {
    /// The scratch theme file the terminal shows while an editor is open.
    var previewThemeURL: URL? {
        overridesURL?.deletingLastPathComponent().appendingPathComponent("theme-preview")
    }

    /// Opens an editor on `theme`: a new copy, or the custom theme itself. Shows the
    /// draft in the terminal right away.
    func beginEditing(_ theme: ThemeInfo, asCopy: Bool, slot: ThemeSlot) -> ThemeEditorState? {
        guard let text = try? String(contentsOf: theme.url, encoding: .utf8) else { return nil }
        let draft = ThemeDraft(text: text, basedOn: asCopy ? theme.name : nil)
        let editor = ThemeEditorState(
            draft: draft,
            name: asCopy ? ThemeDraft.copyName(of: theme.name, themes: themes) : theme.name,
            originalName: asCopy ? nil : theme.name,
            slot: slot,
            savedThemeValue: overrides.value(for: "theme"),
            model: self)
        preview(editor)
        return editor
    }

    /// Writes the draft to the preview file and points the edited slot at it.
    func preview(_ editor: ThemeEditorState) {
        guard let url = previewThemeURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(editor.draft.text.utf8).write(to: url, options: .atomic)
        } catch {
            Ghostty.logger.warning("settings: could not write theme preview: \(error.localizedDescription, privacy: .public)")
            return
        }
        let base = themeChoice ?? .single(url.path)
        set("theme", base.applying(url.path, to: editor.slot).configValue)
    }

    /// Puts the theme back as it was before editing.
    func cancelEditing(_ editor: ThemeEditorState) {
        editor.cancelPendingPreview()
        set("theme", editor.savedThemeValue)
        removePreviewFile()
    }

    /// Saves the draft as a custom theme and applies it to the edited slot.
    func saveEditing(_ editor: ThemeEditorState) throws {
        editor.cancelPendingPreview()
        let name = editor.name.trimmingCharacters(in: .whitespaces)
        let folder = ThemeCatalog.userFolder
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let old = editor.originalName, old != name {
            // Moving first keeps a case-only rename from deleting the new file.
            try FileManager.default.moveItem(at: folder.appendingPathComponent(old), to: url)
        }
        try Data(editor.draft.text.utf8).write(to: url, options: .atomic)

        var base = editor.savedThemeValue.flatMap { ThemeChoice(configValue: $0) } ?? userConfigThemeChoice
        if let old = editor.originalName, let renamed = base?.replacing(old, with: name) { base = renamed }
        set("theme", (base ?? .single(name)).applying(name, to: editor.slot).configValue)
        removePreviewFile()
        reloadThemes()
    }

    /// Deletes a custom theme. Wherever it was in use, the theme it came from takes its
    /// place, or Bench's theme setting is cleared when that one is gone too.
    func deleteCustomTheme(_ theme: ThemeInfo) {
        guard theme.isCustom else { return }
        let text = (try? String(contentsOf: theme.url, encoding: .utf8)) ?? ""
        let fallback = ThemeDraft(text: text).basedOn.flatMap { based in
            themes.contains { $0.name == based && $0.name != theme.name } ? based : nil
        }
        do {
            try FileManager.default.removeItem(at: theme.url)
        } catch {
            Ghostty.logger.warning("settings: could not delete theme: \(error.localizedDescription, privacy: .public)")
            return
        }
        if let current = themeChoice, current.light == theme.name || current.dark == theme.name {
            set("theme", current.replacing(theme.name, with: fallback)?.configValue)
        } else {
            ghostty.reloadConfig()
        }
        reloadThemes()
    }

    /// The `theme` in the user's own config file, ignoring Bench's overrides.
    var userConfigThemeChoice: ThemeChoice? {
        guard let text = try? String(contentsOfFile: userConfigPath, encoding: .utf8) else { return nil }
        return ThemeChoice(configValue: SettingsOverrides(text: text).value(for: "theme"))
    }

    private func removePreviewFile() {
        guard let url = previewThemeURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

extension ThemeChoice {
    /// Swaps `old` for `new` on every side that uses it. With no `new`, a pair keeps its
    /// other side for both appearances; a single theme becomes nil.
    func replacing(_ old: String, with new: String?) -> ThemeChoice? {
        switch self {
        case .single(let name):
            guard name == old else { return self }
            return new.map { .single($0) }
        case .pair(let light, let dark):
            let l = light == old ? new : light
            let d = dark == old ? new : dark
            switch (l, d) {
            case let (l?, d?): return .pair(light: l, dark: d)
            case let (l?, nil): return .single(l)
            case let (nil, d?): return .single(d)
            case (nil, nil): return nil
            }
        }
    }
}
