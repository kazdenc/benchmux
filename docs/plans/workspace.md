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
