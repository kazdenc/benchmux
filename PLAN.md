# Workspace plan: contexts, terminal, workbench

## Goal

One window holds every project. A left rail lists contexts (one per project). Picking a
context swaps the middle panel to that project's terminal tabs and the right panel to its
workbench: a web preview for web projects, a simulator view for Xcode projects.

## Quality bar

Beat macOS desktops plus loose windows at getting back to a project. One click or one
keystroke lands on the project's terminal tabs and its preview, with nothing to hunt for.
The rail also shows which projects need attention, which desktops cannot do.

## Layout

```
+-------------+----------------------------------+------------------------+
| Contexts    |  zsh    claude    dev         +  |  localhost:5173     R  |
|             +----------------------------------+------------------------+
| * Ergbook   |  ~/Lab/ios/Ergbook %             |                        |
|   reel-st.. |                                  |   web page             |
| o terminal  |                                  |   or simulator view    |
|   Core      |                                  |                        |
|             |                                  |                        |
| + Add       |                                  |                        |
+-------------+----------------------------------+------------------------+
  rail           terminal (tabs per context)        workbench (per context)

  *  needs attention (bell or notification)     o  command running
```

- Rail: about 200px, collapsible to hidden. Sentence case names, system sidebar styling.
- Terminal: the existing Ghostty surface and splits, unchanged. Tabs belong to the context.
- Workbench: hidden by default for contexts with nothing to preview. Resizable divider.

## Ground rules

- New code lives in `macos/Sources/Features/Workspace/`. Edits to upstream files stay small
  and marked with a `// Workspace:` comment, so merges from `upstream` stay cheap.
- Internal Ghostty names (`GhosttyKit`, `ghostty_*`) stay as they are.
- macOS only. The GTK app is untouched.
- Pull requests go to `kazdenc/benchmux` only, never to `ghostty-org/ghostty`.
- Saved files (`workspace.json`, `window.json`) stay readable forever. A change to either
  format adds a fixture to `WorkspaceSavedFilesTests` with the file as the old build wrote
  it; fixtures are never edited or removed. Readers take defaults for missing or unknown
  fields and skip entries they can't read.
- Verification per phase: `zig build`, Swift unit tests in `macos/Tests` for anything with
  logic, and a look at the running app only where layout or feel is the deliverable.

## Phases

- [x] **1. Own identity and three-pane shell.** (e7d58223a) Give the fork its own bundle ID so its
  saved windows and settings stay separate from the installed Ghostty. Wrap the terminal
  in a three-pane layout: a rail with one placeholder context, the terminal, an empty
  workbench that toggles with a shortcut. Verify: build, then a look at the window.
  This phase also answers the open technical question: whether one window can hold
  several split trees and swap them through `BaseTerminalController.surfaceTree` without
  closing the hidden shells. If it cannot, phase 3 uses one hidden window per context.

- [x] **2. Contexts that own a terminal.** (65f3a35, reworked after QA) A context starts
  empty with its own terminal (+ or Control-Command-N) and maps itself when that terminal
  `cd`s into a project: the repository root inside a git repo, otherwise the first folder
  outside home. Name follows the folder until renamed; kind (web, Xcode, other) is
  detected from `package.json` or an `.xcodeproj`. Clicking a context swaps the terminal
  while other contexts' shells keep running. Mapped contexts are saved as JSON in
  Application Support; selecting one with no terminal opens a new one in its folder.
  No folder picker, by decision at QA. Verify: unit tests for mapping, naming and the
  store; a look at switching.

- [x] **3. Tabs per context.** (5ffd780, 387ef7f) Each context owns several terminal tabs in a tab strip above
  the terminal, and native window tabs are off for workspace windows (today each native
  tab is its own window with its own rail). Shortcuts: Control-1 to 9 for contexts.
  Background contexts keep routing bell and exit events. Verify: unit tests for the tab
  and context state; a look at switching with a long-running command in the background.

- [x] **4. Web workbench.** (22f5350, d3f22e4) A `WKWebView` per web context with a URL field, back, reload
  and width presets (phone, tablet, full). The page and scroll position survive a context
  switch. A button opens the same URL in the default browser. Verify: unit tests for URL
  handling; a look with a real dev server.

- [x] **5. Attention in the rail.** (00ce111, titlebar redesign 7acdc14) A dot when a context's terminal rings the bell or
  posts a notification, a running mark while a command runs, cleared when the context is
  opened. Sources: bell, OSC 9 and 777 notifications, command-finished events from shell
  integration. Verify: unit tests for event-to-badge mapping; a look with `sleep 5; tput bel`
  in a background context.

- [x] **6. iOS workbench.** (e7f40a9, fd375fb, a84d4e3, 89bd78b) A live view of the context's simulator in the right panel,
  with boot and "Show Xcode" buttons. It reads the simulator's screen surface from Xcode's
  CoreSimulator service, so it needs no permission and no Simulator window. Touches and keys
  go through `axe serve`. Verify: build; a look with a booted
  `Lab-<App>` simulator.
  Added after QA: Run and Stop in the panel's toolbar. Run builds the scheme for the
  simulator on screen, installs the app and launches it; a failed build shows its first
  errors over the simulator with the full log one click away. Verify: unit tests for the
  `xcodebuild` arguments and parsing; a look with a real project.

- [x] **7. Restore and polish.** (197e6ea, 117acf0) Contexts, tabs, splits, working
  folders, pane widths and the active context come back at launch. Rename, reorder (drag)
  and remove in the rail. Check the result against the
  quality bar and name where it falls short. Verify: unit tests for restore; quit and
  relaunch.

- [ ] **8. Mac apps in the workbench.** Run works for a macOS scheme. The destination menu
  lists "My Mac" first when the scheme supports macOS (`SUPPORTED_PLATFORMS` contains
  `macosx` in `-showBuildSettings`), and it becomes the default for a Mac-only scheme.
  Run builds with `-destination platform=macOS`, reads the product the same way, then
  opens the app through `NSWorkspace.openApplication` with a new instance, quitting the
  copy Run started last time. Stop terminates that `NSRunningApplication`, and an app that
  quits by itself reads as stopped. The app opens in its own window; the panel shows the
  build state and a "Show app" button that brings it to the front. A failed build shows
  its first errors in the panel, as for iOS. Verify: unit tests for the macOS
  arguments and platform parsing; a look with a real Mac project (this repo's Ghostty
  scheme is too heavy, so a small one in `Lab/macos/`).
  Built 2026-12-19, unit tested, unseen running. `SimulatorDevice.mac` is the "My Mac"
  destination (`platform=macOS`); `WorkbenchBuildModel` reads each scheme's platforms once
  in the background and opens the app with `NSWorkspace`, watching `isTerminated`. Tabula
  and Murmur report `SUPPORTED_PLATFORMS = macosx`, so My Mac is their default. The View
  menu item is now "Run App". QA: `dev run`, open a workspace on `Lab/macos/Tabula`.

  ```
  +------------------------------------------+
  | [My Mac v]  Scheme v        Run  Stop    |
  +------------------------------------------+
  |                                          |
  |        Bench Demo is running             |
  |        in its own window                 |
  |                                          |
  |             [ Show app ]                 |
  |                                          |
  |  Built 14:02 · 38 s                      |
  +------------------------------------------+
  ```

## Deferred

- Rest of the rebrand: settings, docs links and config paths still say Ghostty. Done on
  2026-12-19: name, menu titles, icon, About window, alerts, debug banner (lines marked
  `// Workspace: rebrand`); `dev run` names the dev copy "Bench Dev" after each build.
- Signing the daily copy with a stable identity, so permissions survive an update.

## Open questions

- Menu items use Title Case ("New Context", "Toggle Sidebar") to match the macOS menu
  bar, an exception to the sentence-case rule. Unconfirmed; the user has not answered.

## Handoff (2026-12-19, all seven phases passed QA)

Every phase passed QA and PR #1 is merged into `main`. What
comes next is in Deferred: the rest of the rebrand. The sidebar became a floating panel with a
collapse button on 2026-12-19: a solid rounded panel under a compact toolbar titlebar
(glass was dropped for clipping the terminal's bottom edge). The user approved the look.

Against the quality bar: one click or Control-number lands on a project's tabs and its
preview, and the rail shows which projects want a look, so it beats desktops plus loose
windows. Where it falls short: a relaunch brings back shells in their folders and loses
scrollback and running commands; only one window is restored.

Phase 7 as built: `WorkspaceSnapshot` (tested) is the saved window, written to
`window.json` beside `workspace.json` one second after any change and at quit. Each tab
is saved as its `SplitTree` JSON, the same encoding upstream's window restoration uses,
so splits and each pane's folder come back. The only workspace window open reads the
file (`makeWorkspace`); a second window starts a new workspace as before. Shells of
workspaces not yet opened start when the workspace is first shown
(`WorkspaceState.pendingTabs`). Workspaces are the window's windows (2026-12-19): New Window (⌘N) adds a workspace to the
front window's rail, starting in the home folder like the + button, and several workspaces
may share a folder, numbered "Fasted", "Fasted 2". This replaced the phase 7 rule that
merged a second workspace on a folder into the first. Closing a workspace's last tab
(⌘W, or its shell exiting) closes the workspace: it leaves the rail and the one below
comes on screen; closing or removing the only workspace leaves the window open on an empty state (the folder pixel art and a New Workspace button); ⌘N, ⌘T or the + button start one. Its saved preview
address, simulator and scheme go with it.

Shape language (2026-12-19): every control is a pill from `WorkspacePills.swift`. Tabs,
fields (`pillField`), menus and text buttons (`PillButtonStyle`) are capsules at the tab
height; icon buttons (`PillIconButtonStyle`) are circles that fill on hover; rail rows
select with a capsule. Fills are tints of the text color (`PillMetrics`), so they follow
the theme. New controls use these instead of system bordered styles.

Rail icons (2026-12-19, unit tested, unseen running): each row shows the project's own
icon, else a letter tile colored from its name, in place of the hammer, globe and folder.
`WorkspaceIcons.projectIcon` takes the largest light image of an `AppIcon.appiconset`
within three folders of the root (skipping dependency and build folders), else a web icon
from a fixed list (`app/icon.png`, `public/favicon.svg` and the like). An Icon Composer
`.icon` has no flat image, so those projects get the tile. Change Icon… on the row's menu
picks a color, a symbol or an image; a picked image is copied as a 64 px PNG into the
`icons` folder beside `workspace.json` and stored by name in the context's `icon` field.

Dev server detection (2026-12-19, unit tested, unseen running): every two seconds the
window reads the visible text of a web workspace's panes that have a command running
and looks for a local address (`WorkbenchURL.devServer`). One that just appeared is
loaded when the preview is empty or its page failed, so starting the server fills or
revives the preview; a page that is up is left alone. Agent panes are skipped, so a
server Claude starts is not picked up. Moved here from Deferred.

Rail marks (2026-12-20, unit tested, unseen running): one mark per row, strongest first.
A blue dot when the bell rang or a notification went up while away (an agent waiting on
you), red when a command exited non-zero while away, the dev server's port, a spinner
while an agent pane's visible text keeps changing between two-second scans, and a grey dot
when a command finished while away. Opening the workspace clears the away marks
(`WorkspaceAttention.mark(for:)`). The old ring for "a command is running" is gone: agents
and servers kept it lit all day. Unchecked: Codex's working and waiting signals.

Rail folders (2026-12-20, unit tested, unseen running): workspaces can sit in folders
(`WorkspaceGroup`, stored as `groups` in `workspace.json` version 3, with each context's
`groupID`). Loose workspaces stay at the top and folders follow, so a drop is never
ambiguous: a dragged row joins the folder whose line is above it, or none above the first
folder. The folder button beside + or a row's Move to Folder menu makes one and starts
its rename. Clicking a folder line opens or closes it; closed, it shows its strongest mark
and reads as selected when it holds the workspace on screen. Selecting a workspace inside
a closed folder (Control-number) opens it. Delete Folder keeps the workspaces, loose.
`contexts` stays in rail order, so Control-number and the close neighbor follow the rail.
Folders can't be reordered by dragging yet; they keep the order they were made in.

Agent resume (2026-12-19, Claude passed QA, Codex unseen): a pane that was running Claude
Code or Codex when the window was saved reopens that conversation. At each save
`WorkspaceAgents` looks at the pane's foreground process. Claude Code keeps
`~/.claude/sessions/<pid>.json` with the session ID; Codex's ID is read from the
`rollout-…-<uuid>.jsonl` its process holds open (assumed, never seen on a live Codex) or
from `codex resume <uuid>` on its command line. The restored shell types
`claude --resume <id>` or `codex resume <id>`; without an ID it falls back to
`claude --continue` or `codex resume --last`. Flags the agent was started with are not
replayed. Both lookups lean on files the tools don't document, so a tool update can
drop a pane back to the fallback.

Known gaps in restore: scrollback and running commands do not come back, only the shell
in its folder. A pane's folder comes from shell integration; without it the shell starts
in the default folder. The dev copy is quit with `kill`, which skips the save at quit, so
the file is at most a second old. With two windows open, the one that changed last is the
one saved.

Build controls as built: `XcodeBuild` (tested) holds the `xcodebuild` arguments and
parsing, `WorkbenchBuildModel` runs them. Run is `xcodebuild build -scheme <s>
-destination id=<udid>` into Xcode's own DerivedData, then `-showBuildSettings -json`
for the app path and bundle ID (kept per scheme and device), then `simctl boot`,
`install` and `launch --terminate-running-process`. The scheme is the saved pick, else
the one named after the project, else the first; with more than one, the simulator menu
lists them. View menu: Run in Simulator (Control-Command-R) and Stop (Control-Command-.).
Stop knows only about an app Run launched; one that quit by itself still reads as running.

Real devices (asked for at QA, unseen running): the destination menu lists paired devices
from `devicectl list devices` under Devices, above the simulators. Run on one builds with
`-allowProvisioningUpdates`, then `devicectl device install app` and `process launch
--terminate-existing`; Stop ends the process ID the launch reported. The panel shows a
note in place of a screen. The listing is kept for ten seconds because asking takes one
or two. Also at QA: Home and Rotate moved to a bar under the simulator's screen, hidden
for a real device.

Phase 6 as shipped: Xcode contexts show their workbench by default, with a simulator
menu (Running, Lab, Other), Home, Rotate view, Show in Simulator and Open in Xcode. The
device is the saved pick, else `Lab-<folder or project name>`, else any booted device; a
shut-down device offers Boot.

The panel reads the simulator's screen surface straight from Xcode's CoreSimulator
service (`SimulatorFramebuffer.m`, private API through the Objective-C runtime), the way
the Simulator app does. No Screen Recording permission, no Simulator window, and headless
devices (how `sim-ensure.py` boots) work. The first build used ScreenCaptureKit and was
dropped at QA for its permission prompt; `axe stream-video` was measured at 6 fps and
dropped too. Logic lives in `SimulatorDevices.swift` (tested), the model, view and panel
in `WorkbenchSimulator.swift`. A 60 Hz timer redraws when the surface's seed changes and
stops while the panel is off screen.

Input was pulled forward from Deferred at QA: clicks, drags, scrolling and typing go to
the simulator through one `axe serve --udid` process per device on screen
(`SimulatorInput.swift`, tested). Each `axe` touch command takes 150 to 800 ms (measured),
so a gesture is sent whole when the finger lifts: a tap, a long press, or a swipe at the
speed it was made. Streaming every move queued 60 commands a second and lagged badly.
Nothing moves under the finger while dragging. A Home button sits in the toolbar.
Tried and ruled out for live touch: Indigo messages through SimulatorKit's
`SimDeviceLegacyHIDClient` send without error and do nothing on an iOS 27 runtime, which
takes input through the `dtuhidd` digitizer service that `axe` wraps. `axe` is
looked for in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`; without it the
panel is view only.

Known gaps: the surface is always upright, so a landscape
simulator needs Rotate view by hand; the corner radius is a guess (13% of the short side)
with no bezel. A future Xcode that changes CoreSimulator shows "Couldn't read the screen".

Working here:

- `dev install` builds the release app (`ReleaseFast`, into `zig-out-release/`) and puts
  it in `/Applications` as "Bench", setting the bundle name and signing it again (Xcode's
  generated plist always names it Ghostty). It
  runs under `com.benchmux.bench`, so its settings and saved workspaces are apart
  from the dev copy's; the first install copies the dev copy's workspaces over. The build
  is ad hoc signed, so macOS may ask again for permissions after each install.
- `dev run` quits the dev copy, builds and reopens it; `dev test` runs the workspace unit
  tests. After a release build, `dev test` once failed with "There is no XCFramework
  found" while the framework was on disk (2026-12-19, cause not found); it passed again
  after the next builds. Both work from the repo root through the shell's `dev` function, which runs `./dev`. The notes below are what it does by hand.
- Build from the repo root with a bare `zig build` (no pipe, no `cd`, so the sandbox
  exclusion applies). Run from a subfolder, zig writes a 419 MB `macos/GhosttyKit.xcframework`
  copy there, and if it lands under `macos/Sources` Xcode fails with "Multiple commands
  produce ghostty-internal.a". Zig hides xcodebuild errors; to see them, run
  `xcodebuild build -project macos/Ghostty.xcodeproj -scheme Ghostty -configuration Debug -destination platform=macOS`.
- Tests: `xcodebuild test ... -only-testing:GhosttyTests/WorkspaceStateTests -only-testing:GhosttyTests/WorkspaceContextTests -only-testing:GhosttyTests/WorkspaceStoreTests`.
  A test that hangs shows up only as "crashed with signal term"; read the xcresult with
  `xcrun xcresulttool get test-results tests --path <bundle>`.
- Quit the running dev copy before `zig build`: rebuilding replaces the bundle under it and
  the old process hangs in libobjc (seen 2026-12-19).
- Launch with `open zig-out/Ghostty.app`, never the binary directly: a direct launch
  passes this session's environment (CLAUDE_CODE_CHILD_SESSION) into the user's shells.
  Quit the old copy first (`pgrep -fl zig-out/Ghostty.app`, then `kill <pid>` alone).
  `open` sometimes fails once with "Launchd job spawn failed" right after a kill; retry.
- Swift files under `macos/Sources` are picked up automatically (synchronized groups).
  SourceKit errors in the editor are stale; trust the build.

Code map for phase 3:

- `macos/Sources/Features/Workspace/`: `WorkspaceState` (per window: layout, active
  context, parked trees), `WorkspaceStore` (app-wide contexts, JSON), `WorkspaceContext`,
  `WorkspaceView` (rail, terminal, workbench), `TerminalController+Workspace` (switch,
  new, remove, empty-tree fallback), `WorkspaceMenu`.
- Upstream hooks, each marked `// Workspace:`: `TerminalController` (lazy `workspace`,
  `WorkspaceView` in `windowDidLoad`, empty-tree fallback in `surfaceTreeDidChange` and
  `replaceSurfaceTree`), `AppDelegate.applicationDidFinishLaunching`, `DockTilePlugin`.
- Native tabs: `TerminalWindow.tabbingMode` (TerminalWindow.swift ~101) and the
  `addTabbedWindowSafely` path in `TerminalController.swift` ~466. Each native tab is its
  own window and controller, so today it gets its own rail; `makeWorkspace` makes a new
  tab join the key window's active context.
- Parked trees lose their `surfaceControllers` mapping (`BaseTerminalController.updateSurfaceControllers`),
  so bell, title and exit events from background contexts go nowhere. Phase 3 must keep
  the mapping for parked surfaces; phase 5 needs it for badges.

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

Deferred: tinting Bench's chrome (rail, tab strip) from the theme. `DESIGN.md` keeps chrome
in system colors on purpose; revisit after S2 if themes make the chrome look off.

---

# Performance plan: background work and memory of the workspace layer

## Goal

Bench with many contexts open costs about what Ghostty costs with one window. Work and
memory in the workspace layer stop growing with every hidden context. Ghostty's core
(`src/`) is untouched.

## Quality bar

Better than stock Ghostty with the same shells spread over native tabs at idle cost. With
six contexts open, each running an agent, and one on screen, Bench's CPU and wakeups stay
within reach of that Ghostty window's. P0 records both numbers; P5 compares them.

## Ground rules

- Changes stay in `macos/Sources/Features/Workspace/`; edits to upstream files stay small
  and marked `// Workspace:`.
- No behavior change the user can see, except where a phase says so.
- Each phase reports the P0 measurement again, so every fix has a before and an after.

## Phases

- [x] **P0. Baseline.** (e44c7820e: `dev measure` and `dev tick`; the fixed-scene numbers
  were skipped at QA and are still to record) A script in `dev/` that samples the running Bench for 60 seconds:
  CPU, wakeups per second and memory footprint, for the app and its web content
  processes. Run it on a fixed scene (six contexts, an agent ticking in each, one on
  screen, a web preview in two) and on stock Ghostty with the same shells. Numbers go in
  this file. Verify: the script runs twice within 10% of itself.

- [x] **P1. Hidden terminals stop rendering.** (5278d8629) A tab or context that leaves the screen
  tells its surfaces they are occluded; one that comes on screen tells them they are
  visible, following the window's own occlusion. Covers tab switch, context switch,
  restore, a shell that exits while hidden, and a window that is covered and uncovered
  while tabs are hidden. Verify: unit tests for which surfaces are told what on each
  switch; P0 numbers again; a look at switching back to a busy hidden tab to confirm it
  paints at once with current content.

- [x] **P2. The scan leaves the main thread.** (e056a9c95) The agent in a pane is remembered per pane
  and foreground process, so the process lookups run only when the foreground process
  changes or the answer is 30 seconds old (a shell can become an agent under the same
  process ID, and an agent can start a new conversation). The lookups run on a background
  queue; the panes' text is still read on main, where a closing surface cannot be freed
  mid-read. The timer slows to
  10 seconds while the app is inactive and returns to 2 when it activates. Verify: unit
  tests for the cache (hit, new process, pane closed) with an injected lookup; P0 numbers
  again.

- [x] **P3. Saves only when something saved changed.** (792779cfd) A save is asked for by changes to
  the saved fields (tabs, trees, panel layout, active context), and no longer by
  attention dots or titlebar height. The snapshot is built on main from the P2 cache,
  encoded and written on a background queue, and skipped when its bytes match the last
  write. The quit-time save stays synchronous. Verify: unit tests that an attention
  change asks for no save and an unchanged snapshot writes nothing; saved-file fixtures
  still pass.

- [x] **P4. Narrower redraws and small fixes.** (200fdeac5) Attention moves to its own object that the
  rail alone observes. Custom rail icons come from `WorkspaceIconCache`. The simulator
  mirror stops its 60-a-second check while the window is covered (a timer that follows the
  window's occlusion: the display link on a view needs macOS 14 and the app targets 13).
  Dropped: holding the divider's width until mouse-up. The terminal and preview resize
  live during a drag, which is the feel worth keeping and the real cost of the drag.
  Verify: unit tests; a look at the rail dots, a picked icon and the simulator mirror.

- [ ] **P5. Bar check.** P0's scene measured again against the quality bar, with where it
  falls short. Verify: numbers in this file.

## Handoff (2026-12-20, P0 to P4 merged, P5 still open)

P0 to P4 are merged into `main` from PR #4 with no measurement recorded, so the quality
bar is unchecked and P5 stays open. It needs three rows from `dev measure`, each on the
same scene: six workspaces with `dev tick` running in each, one on screen, a web preview
in two. Take the "before" row first: it needs the installed Bench from before this
branch, and the next `dev install` replaces that copy for good.

| copy | CPU | wakeups | memory | web CPU | web wakeups | web memory |
|---|---|---|---|---|---|---|
| Bench before (installed copy, built before this branch) | | | | | | |
| Bench after (`dev install` from the worktree) | | | | | | |
| Ghostty, six tabs | | | | | | |

End each `dev tick` with Control-C before quitting, or its pane reopens as a real
`claude` session. `dev install` quits the running Bench, shells included.

Deferred, needs a decision: releasing web previews of contexts not seen for a while. It
caps memory at two or three live pages and costs the scroll position and page state of
the ones released. Decide after P0 shows what a parked preview costs.

# Release plan: a build a stranger can download

## Goal

Someone who has never heard of Bench downloads Bench from benchmux.com, opens it
and keeps it up to date. The app, its files on disk and its update flow carry the Bench
name only, with Ghostty credited as the upstream.

## Quality bar

As good as stock Ghostty at install and update. On a Mac that has never seen Bench, the
DMG opens with no Gatekeeper warning, the first launch shows a usable empty window, and
a later version arrives through Check for Updates. A search of the installed bundle and
of `~/Library` for the fork's old name finds nothing.

## Audit (2026-12-20)

What the release audit found, which the phases below answer:

- The installed copy is signed ad hoc with no team; `DEVELOPMENT_TEAM` is empty.
- Check for Updates shows "Run dev install in the terminal repository". The plist holds
  Ghostty's Sparkle key and `UpdateDelegate.swift` names Ghostty's feeds.
- `dev install` is the only build path. No DMG, no version beyond 0.1 build 1.
- The old bundle ID is in the Xcode project (6 places),
  `DockTilePlugin.swift`, `SettingsOverrides.swift`, `WorkspaceAttention.swift`,
  `WorkspaceStore.swift` and `dev`.
- The simulator picker has a "Lab" section and picks a `Lab-<project>` device first.
- Help and the About buttons open ghostty.org; the About commit link points at
  `ghostty-org/ghostty` with a fork commit, a dead link. The bundle carries no Ghostty
  credit or licence text.
- The repo is public with Actions on. Upstream's workflows are gated to `ghostty-org`,
  so they run as no-ops. 80 commits carry the Gmail address as author. `CLAUDE.md`,
  `README.md` and this file name paths on the maker's machine.
- The performance plan's P5 rows above are still empty.

## Ground rules

- The bundle ID is `com.benchmux.bench` (dev copy `com.benchmux.bench.debug`, dock tile
  `com.benchmux.bench-dock-tile`). It changes once, before anyone outside has a copy.
- Bench keeps reading the Ghostty config (`~/.config/ghostty`) and Settings keeps calling
  it that. A Ghostty user's setup carries over, and that is a feature.
- Signing keys, the Sparkle private key and notary credentials live in the keychain.
  Nothing secret enters the repo or a script.
- Edits to upstream files stay small and marked `// Workspace:`.
- Nothing goes live without a yes: the DMG upload, the appcast and the site's download
  button each wait for one.

## Phases

- [x] **R1. Bundle ID.** (8dcbe5273) The old bundle ID becomes `com.benchmux.bench`,
  with the fallback strings, notification names and log subsystem read from one constant.
  `dev install` moves this Mac's own data across once: the Application Support folder
  (workspaces, window, `settings.ghostty`, custom themes) and the defaults domain. The
  old name's clean-up in `dev` goes. Costs: macOS asks again for the permissions
  granted to the old ID. Verify: build; workspace tests; a search for the old ID in
  `macos` and `dev` returns only the one-time migration lines; a look at the installed copy to
  confirm the rail, settings and themes came across.

- [x] **R2. Simulators without the house convention.** (291472066) The picker's "Lab" section goes;
  devices list as booted, then the rest. The first pick becomes a device named after the
  project, exactly or after a prefix and a hyphen, so `Lab-Ergbook` still matches for
  `Ergbook` and so does `Dev-Ergbook`. Verify: `SimulatorDevicesTests` updated for the
  new rule; a look at the picker.

- [x] **R3. Links, About and credit.** (04d8f9daa) Help opens benchmux.com. About shows version,
  build and commit as plain text, a Website button, and a line "Built on Ghostty" that
  links to ghostty.org. Ghostty's licence ships in the bundle's Resources. The version
  becomes 0.1.0 with a copyright string under the publisher name. Release notes links
  point at benchmux.com/changes. Verify: build; a look at About and the Help menu.

- [ ] **R4. A signed, notarized DMG.** `dev release` builds the universal release app,
  names it Bench, signs it with the Developer ID identity and the hardened runtime,
  notarizes with `notarytool` from a keychain profile, staples, and writes
  `Bench-<version>.dmg` to a git-ignored folder. Needs from the user: a Developer ID
  Application certificate on this Mac and an app-specific password stored as a notary
  profile. Verify: `spctl -a -vv` accepts the app; `stapler validate` passes; the
  simulator workbench mirrors a device in the signed copy (it loads CoreSimulator, which
  may need the library-validation entitlement that `GhosttyReleaseLocal.entitlements`
  already carries); the web preview loads a dev server.

- [x] **R5. Updates.** (8d72bb844) A new Sparkle key pair, private half in the keychain. The plist
  takes the new public key and the feed becomes `https://benchmux.com/appcast.xml`.
  Check for Updates runs Sparkle again and the automatic check follows the `auto-update`
  setting. `dev release` signs the DMG for Sparkle and writes the appcast entry. The DMG
  is hosted on Cloudflare R2 behind `dl.benchmux.com` (40 MB, over the 25 MB file limit
  for a Workers site), and the appcast sits beside it at `dl.benchmux.com/appcast.xml`.
  The feed URL lives in `UpdateDelegate.swift`: Xcode preprocesses the Info.plist, and the
  `//` in a URL reads as a comment there. Verify: install
  0.1.0, publish a 0.1.1 to a test feed, update in place and confirm workspaces survive.

- [x] **R6. Repo and docs.** (6172547e2) `README.md`, `CLAUDE.md`, `DESIGN.md` and this file lose the
  paths on the maker's machine; the fork summary at the top of the README speaks to a
  reader outside. Upstream workflows that can never run here are switched off on GitHub
  and left in place, since deleting them would conflict with every upstream change to
  them; the workspace tests get one workflow of their own on macOS. Commits from here on use the GitHub noreply address.
  Verify: a search for the maker's home folders finds nothing tracked; the new workflow
  passes on the PR.

- [ ] **R7. Bar check and go live.** (0.1.0 live 2026-12-20; fresh-account check and P5 rows open) In a fresh macOS user account: download, open,
  first launch, a new workspace, a web preview, quit and reopen. With `DEVELOPER_DIR`
  pointing nowhere: the simulator workbench says Xcode is missing and nothing hangs. The
  performance plan's P5 rows get recorded. Then, on a yes: upload the DMG, publish the
  appcast, switch the site's download button to the DMG, add the line to
  `src/changes.ts` and bump `updated`. Verify: the quality bar, line by line, with where
  it falls short.

## Open questions

- **Repo visibility.** House rule says private; the repo is public. Staying public suits
  an MIT fork and lets About link to the source. Going private hides the history. R6
  assumes public; say "private" and R3's source link and R6's workflow change with it.
- **Gmail in history.** 80 commits on `main` carry it. Removing it rewrites history and
  needs a force push. Left alone unless asked.
- **Signing name.** Decided 2026-12-20: sign with the Developer ID
  certificate on this Mac. The name stays out of the app, the disk
  image and the open dialog; `codesign -dv` and System Information show it.
  `BENCH_SIGN_IDENTITY` switches `dev release` to another certificate later.
- **Notary credentials.** Decided 2026-12-20: `dev release` notarizes with the App Store
  Connect API key in `~/.appstoreconnect`, as Frameclip's release does.

R4 so far (2026-12-20): `dev release --sign-only` builds and signs `release/Bench.app`
with the hardened runtime and `macos/Ghostty.entitlements`; `codesign --verify --deep
--strict` passes. A probe signed the same way loads CoreSimulator, so the simulator
workbench needs no library-validation entitlement. Notarization and the DMG are written
and not yet run.

## Handoff (2026-12-20, Bench 0.1.0 is live)

R1 to R6 are merged. 0.1.0 (build 19277, commit a023432f6) is live: the site's button
downloads `https://dl.benchmux.com/Bench.dmg`, the feed is
`https://dl.benchmux.com/appcast.xml`, and https://benchmux.com/changelog shows 0.1.0. A copy
downloaded with a quarantine flag passes Gatekeeper as notarized Developer ID.

- **A release:** add lines to the `"next"` entry in the site's `src/changes.ts`, bump the
  version (`MARKETING_VERSION` in the Xcode project), commit on main, then `dev release`
  and `dev publish`. Publish needs `wrangler login` and the site's folder in `.bench-site`.
- **Still open in R7:** the fresh macOS account check (download, open, a project, a web
  preview, quit and reopen) and the P5 rows above. The "before" row can no longer be
  measured: the old installed copy is gone.
- **0.1.0 links to `/changes`** from About and its update notes; the site redirects it.
- **Keys:** Sparkle's private key is in the login keychain, account `bench`. Losing it
  strands every installed copy on its version, so back it up
  (`generate_keys --account bench -x <file>`).
