# Bench (Benchmux)

A fork of Ghostty for macOS: one window with a rail of projects, each with its own terminal
tabs, and a workbench beside them (web preview or simulator). Repo `kazdenc/benchmux`.
The fork's summary is the top of [README.md](README.md); plans, decisions and handoffs are
in [docs/plans/](docs/plans/README.md), its look in [docs/DESIGN.md](docs/DESIGN.md); new code
lives in `macos/Sources/Features/Workspace/` and `macos/Sources/Features/Settings/`. `AGENTS.md` is
upstream Ghostty's guide: use its build and test commands, and ignore its issue and PR rules,
which are meant for upstream contributors.

## App

- `dev run` builds and opens the dev copy, `dev test` runs the workspace tests, `dev install`
  puts the release build in `/Applications/Bench.app`, `dev release` makes the signed,
  notarized DMG and its update feed entry in `release/`.
- **Commits** use the GitHub noreply address, set in this clone's git config.

## Website: benchmux.com

The landing site is a separate repo. Where it is checked out
on this machine is in `CLAUDE.local.md`, which stays out of git. Its own `AGENTS.md` and
`PLAN.md` hold the commands, file map, rules and phase status; read them before working
there.

- **From a session in this repo,** the site folder is outside the Bash sandbox's writable
  area. Run `/add-dir <site folder>` first, or run site commands unsandboxed. Commits
  there land in the site repo.
- **Dev server:** `pnpm dev --port 3320` from the site folder.
- **Keep the site in step with the app.** After a user-facing change lands here, add a line
  to the `"next"` entry in the site's `src/changes.ts`. A release needs nothing more by
  hand: `dev release`, then `dev publish`, uploads the DMG and feed, stamps `"next"` with
  the version and date, bumps `updated` and pushes the site's `main`, which deploys. The window on the home
  page is drawn in code (`src/window/`); when the rail, tabs or workbench change look,
  update it to match.
- **Publisher:** the site and its Privacy and Terms are published by the maker, `@kazdenc`,
  as an individual (`site.publisher` in `src/site.ts`).
