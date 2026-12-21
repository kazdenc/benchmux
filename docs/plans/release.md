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

- [x] **R6. Repo and docs.** (6172547e2) `README.md`, `CLAUDE.md`, `DESIGN.md` and the plans lose the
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
