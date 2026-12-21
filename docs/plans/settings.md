# Settings and theming plan

## Goal

A native settings window (Command-comma) where the terminal's look is picked and tweaked
with no config file and no restart: browse Ghostty's 400+ bundled themes, pair a light and
a dark one, make a custom theme from any of them, and set the font and window glass.

## Quality bar

Beat iTerm2's Profiles > Colors and Ghostty's own `+list-themes` at finding and tuning a
theme. One click applies a theme to every open terminal live; a search narrows the list as
you type; a custom theme starts from any theme and saves in one step.

## Layout

```
+-----------------------------------------------------------------+
|  ( General )  ( Appearance )                                    |  <- toolbar tabs
+-----------------------------------------------------------------+
|  Theme      ( Same for light and dark  v )                      |
|                                                                 |
|  [ Search themes                       ]   [ Duplicate ] [ ... ]|
|  +-----------------------------------------------------------+  |
|  | > Catppuccin Mocha      [##][##][##][##][##][##][##][##]  |  |
|  |   Dracula               [##][##][##][##][##][##][##][##]  |  |
|  |   My Mocha (custom)     [##][##][##][##][##][##][##][##]  |  |
|  +-----------------------------------------------------------+  |
|                                                                 |
|  Font       ( JetBrains Mono  v )   Size [ 13 ]-+               |
|  Window     Opacity ----o----       Blur [x]                    |
|  Cursor     ( Block  v )            Blink [x]                   |
+-----------------------------------------------------------------+
```

- System `Settings` scene, toolbar tab style, grouped form rows.
- Each theme row shows its name and a swatch strip (background, foreground, 8 normal colors).
- Picking "Different for light and dark" shows two theme lists side by side, as tabs.

## Ground rules

- New code lives in `macos/Sources/Features/Settings/`. The user's own Ghostty config file
  is never written. Bench writes its choices to
  `~/Library/Application Support/com.benchmux.bench/settings.ghostty`, loaded after
  every other config file so it wins, and edits only the keys it owns, keeping other lines.
- Custom themes are plain Ghostty theme files in `~/.config/ghostty/themes/`, so the
  installed Ghostty can use them too.
- Changes apply through the existing `reloadConfig()`, debounced while a slider moves.

## Phases

- [x] **S1. Settings window and overrides file.** (4b7dbaac8) Replace the "Coming soon" view with a
  toolbar-tab settings window (General, Appearance) on Command-comma. Add the overrides
  file: load it last in `Ghostty.Config.loadConfig`, and a small store that reads and
  writes owned keys and keeps everything else. One working control to prove the loop:
  font size, applied live. Verify: unit tests for the store (keeps unknown lines, round
  trips, missing file); a look at the window and a live size change.

- [x] **S2. Theme browser.** (e83782f9d) List bundled and user themes with search and swatch strips,
  parsed from the theme files. Clicking a row applies it live. Light and dark pairing
  writes `theme = light:X,dark:Y`. The current theme is selected and scrolled to on open.
  Verify: unit tests for theme file parsing, listing order and the theme value; a look at
  browsing and switching with a busy terminal open.

- [x] **S3. Custom themes.** (a6c836e80) Duplicate any theme into an editor sheet: color wells for
  background, foreground, cursor, selection and the 16 palette colors, each change
  previewed live. Save writes the theme file; rename and delete in the row menu (delete
  falls back to the theme it came from). Verify: unit tests for writing and renaming theme
  files; a look at editing a color and seeing it land in the terminal.

- [x] **S4. Font, window and cursor.** (dc69fabee) Font and cursor live in a Text tab. Font family (monospaced fonts only), size, line
  height, background opacity and blur, cursor style and blink. Verify: unit tests for the
  key mapping; a look at each control.

- [x] **S5. Polish and bar check.** (7966a8249) Up and Down walk the theme list from the
  search field or the list. One "Reset all" in General replaced per-section resets, since
  every row already has its own Reset link.
  Bar check: one click applies a theme live, search narrows as you type, and Duplicate
  then Save makes a custom theme. Short of the bar: a theme set inside a `config-file`
  include isn't shown as selected; the font menu lists names without drawing each font;
  rows show 7 of the 16 colors.

Deferred: tinting Bench's chrome (rail, tab strip) from the theme. `docs/DESIGN.md` keeps chrome
in system colors on purpose; revisit after S2 if themes make the chrome look off.

---
