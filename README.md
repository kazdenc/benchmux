<p align="center">
  <img src="images/bench/icon.png" alt="Bench icon" width="96">
</p>

<h1 align="center">Bench</h1>

<p align="center">
  <strong>Every project in one window.</strong><br>
  A terminal for macOS, built on Ghostty.
</p>

<p align="center">
  <a href="https://dl.benchmux.com/Bench.dmg"><img src="https://img.shields.io/badge/Download_for_Mac-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for Mac"></a>
</p>

<p align="center">
  <a href="https://benchmux.com">benchmux.com</a> ·
  <a href="https://benchmux.com/changelog">Changelog</a> ·
  <a href="https://benchmux.com/privacy">Privacy</a>
</p>

<p align="center">
  <img src="images/bench/window.gif" alt="Bench: a rail of projects, Claude Code in a terminal tab, and a web preview of localhost:5173" width="900">
</p>

## One window, every project

A rail on the left lists your projects. Picking one swaps the middle to that project's
terminal tabs and the right to its **workbench**: a live web preview for web projects, a
simulator with build controls for Xcode projects. One click or Control-number lands on a
project's shell and its preview, with nothing to hunt for.

**Projects** &nbsp; A project maps itself to a folder the first time its shell `cd`s into
one. Group them into folders in the rail, give each an icon and a color, and drag to
reorder. Closing the window and opening it again brings every tab back.

**Agents** &nbsp; Run Claude Code, Codex or any other agent in a tab and get on with
something else. The rail shows a dot when an agent is waiting on you, and a different one
when a command failed, so you see where to look next without cycling windows. A pane that
was running an agent reopens the same conversation.

**Workbench** &nbsp; Type a port and the web preview is up beside your shell. Xcode
projects get a simulator that builds and runs from a button, mirrored into the window
and taking your clicks and keys.

**Themes** &nbsp; Bench reads your Ghostty config, so a Ghostty setup carries over
unchanged. Settings adds a theme picker with live preview, an editor for your own, and a
list of every shortcut.

## Build it yourself

You need Zig 0.17 and Xcode 27.

```sh
./dev run       # build and open a dev copy
./dev test      # run Bench's tests
./dev install   # put a release build in /Applications/Bench.app
./dev release   # make the signed, notarized download
```

## Where things are

Bench is Ghostty plus one layer on top. Upstream's code is left as it ships, so merging
new Ghostty releases stays cheap; the few edits to upstream files are marked `// Workspace:`.

```
macos/Sources/Features/
  Workspace/
    State/        what a window holds: projects, groups, saved files, agent marks
    Rail/         the sidebar: rows, icons, menus, empty-state art
    Tabs/         the per-project tab strip and the terminal controller hooks
    Workbench/    the right panel: tabs, web preview, simulator and Xcode builds
  Settings/       the settings window: themes, shortcuts, Ghostty config overrides
macos/Tests/Features/   unit tests, mirroring the layout above
docs/plans/             each feature's plan: goal, quality bar, phases, handoffs
docs/DESIGN.md          how Bench's own chrome looks and behaves
dev                     the build, test, install, release and publish script
```

## Ghostty

Bench is a fork of [Ghostty](https://ghostty.org), the fast, native terminal emulator by
Mitchell Hashimoto and contributors. Everything about rendering, the terminal itself and
its configuration is theirs; see [ghostty.org/docs](https://ghostty.org/docs) for that.
Ghostty is MIT licensed, and that license is in [LICENSE](LICENSE) and shipped in the app.
`AGENTS.md`, `HACKING.md`, `CONTRIBUTING.md` and `PACKAGING.md` are upstream's, kept so
the build instructions stay with the code. Pull requests go here, not to upstream.

## Credits

Made by [@kazdenc](https://x.com/kazdenc). Built on Ghostty.
