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
