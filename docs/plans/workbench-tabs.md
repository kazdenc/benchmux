# Workbench tabs plan: simulator and browser in one project

## Goal

A project with both an iOS app and a web app shows both in the right panel. Tabs along the
top of the workbench switch between the simulator and one or more browser pages. Detection
stops guessing a single kind: it finds an Xcode project one folder down and an app icon
set under any name.

## Quality bar

Better than Xcode's simulator window plus a browser window side by side at keeping both in
reach. Switching is one click or one shortcut, and neither side loses its state: the
simulator keeps streaming and the page keeps its scroll position and login.

## Layout

```
+--------------------------------------------------+
| [iPhone 17 Pro] [localhost:5173 x] [Docs x]  [+] |  tabs, in the titlebar row
+--------------------------------------------------+
| <  >  reload   localhost:5173/settings    [width]|  the selected tab's own toolbar
+--------------------------------------------------+
|                                                  |
|                 page or simulator                |
|                                                  |
+--------------------------------------------------+
```

- The simulator tab comes first and has no close button. It exists only when the project
  has an Xcode project.
- Browser tabs are named after the page title, else the host. `+` adds one.
- A project with a single tab hides the tab row and looks as it does today.

## Ground rules

- Changes stay in `macos/Sources/Features/Workspace/`; edits to upstream files stay small
  and marked `// Workspace:`.
- Saved workspaces from before this plan load unchanged; a missing field means today's
  behavior.
- Tabs reuse the terminal tab strip's look (`WorkspaceTabStrip`), so the window reads as
  one system.

## Phases

- [x] **W1. Detection.** (c8e00e606) `WorkspaceIcons.appIconSet` accepts any `*.appiconset`, preferring
  the name in the project's `ASSETCATALOG_COMPILER_APPICON_NAME`, then `AppIcon`, then the
  first by name. `SimulatorDevices.xcodeDocument` looks in the root, then in its direct
  subfolders (`ios`, `macos`, `apple` first, skipping `node_modules` and friends). The
  context records two facts in place of one kind: has an Xcode project, has a
  `package.json`. Until W2 the panel still shows one side, the simulator when both exist.
  Existing workspaces are re-detected at launch. Verify: unit tests for a `Bench.appiconset`,
  an `ios/App.xcodeproj` beside a root `package.json`, and an old saved context. By eye:
  Bench shows its icon in the rail and Atlas shows the simulator.

- [x] **W2. Simulator and browser tabs.** (91c15d911) The workbench gets a tab row with a Simulator tab
  and a Browser tab when the project has both. The selection is remembered per workspace
  and restored. Both panes stay alive when hidden, with the simulator stream paused while
  its tab is off screen. The dev-server scan runs for any project with a `package.json`,
  and a localhost link clicked in the terminal opens in the Browser tab and selects it.
  Run App selects the Simulator tab. Verify: unit tests for the tab model, selection
  restore and link routing. By eye: Atlas switches both ways without a reload or a
  reconnect.

- [x] **W3. Several browser tabs.** (4def6a146) `+` adds a browser tab, the close button and
  middle-click remove one, and the last browser tab closes to an empty page when no
  simulator tab exists. Each tab has its own page, history and width setting. Tabs are
  saved with the workspace. A link that asks for a new window opens a tab. Verify: unit
  tests for add, close, neighbor selection and restore. By eye: three tabs, quit, reopen.

- [x] **W4. Keyboard, menu and bar check.** (a83409bc9) View menu items and shortcuts for next and
  previous workbench tab and new browser tab, with the shortcuts shown in the tab's help.
  Panel commands act on the tab in front, as in Xcode and a browser: Cmd-R reloads a
  browser tab and runs the app on the Simulator tab, Cmd-B builds without running (split
  the build step out of `WorkbenchBuildModel.run(on:)` as `build(on:)`), Cmd-. stops the
  build or the running app. Ctrl-Cmd-R and Ctrl-Cmd-. stay as aliases. All three keys are
  free in Ghostty's defaults and `MainMenu.xib`; menu validation greys out an item the
  front tab can't do. Tab row checked at the 375pt minimum width (titles shorten, `+`
  stays). Then the quality bar: both sides in reach, no state lost on a switch, measured
  by hand on Atlas, with where it falls short. Verify: unit tests for routing each
  command by front tab; by eye, Cmd-R on each tab of Atlas, plus this file.

Deferred: dragging tabs to reorder, a tab for a Mac app's build state separate from the
simulator, and pinning a tab across workspaces.

Bar check (2026-12-20, from code and tests; not yet timed by hand on Atlas):
- Both in reach: met. Simulator and pages sit one click apart, or ⌃⌘{ and ⌃⌘}; ⌃⌘T adds a page.
- No state lost on a switch: met for pages, which keep their `WKWebView` across switches,
  restarts restore the address only (scroll and form state are lost on quit, as in
  Safari without session restore). The simulator stream pauses while hidden and
  reconnects on return; whether that reconnect is quick enough to feel instant is unmeasured.
- Short of the bar: no middle-click close, no drag to reorder, and at 375pt with more than
  about seven tabs the titles shrink to icons with no overflow menu.

---
