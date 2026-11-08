# Changelog

All notable changes to NookBar. Format: [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/); release headings match the `vX.Y.Z` tags. Decisions behind these changes: [DECISIONS.md](DECISIONS.md).

## [Unreleased]

### Added

- Settings › Menu Bar: the items NookBar read from the menu bar, left to right, each with its app and whether it is named, a system item or known only by its place; when NookBar read them, from how many apps and in how long, with Read Again; whether a layout could be saved now and why not; and, while Accessibility is not allowed, a note with Allow… and Open System Settings. Nothing in the menu bar is hidden or moved yet, and no layout is saved. (SPEC-FURL-2026-11-08-001)
- NookBar reads other apps' menu bar items through NookBarScanner, read-only, when it starts, when an app opens or quits, when displays change, when Accessibility is granted and on Read Again, and once more 25 seconds later, never on a timer; it keeps running, and shows the last complete reading, when NookBarScanner does not answer. (ADR-FURL-2026-11-08-001)
- Copy Diagnostics and the log give each reading in counts only: apps, items named, system and known only by their place, the time it took, and whether a layout could be saved. (SPEC-FURL-2026-11-08-001)

- The first time NookBar runs, a welcome window shows what it is and where its icon is, offers Accessibility and Screen Recording (Allow… or Not Now) and Open at login (off), and shows where Settings are. Each step can be skipped; if NookBar quits midway, the window comes back at that step. Settings › About › Show Welcome opens it again. (SPEC-FURL-2026-11-07-001)
- Settings › Permissions: Accessibility and Screen Recording, each with its state, what it is for, Allow… and Open System Settings with the pane's path, and a note when one is no longer allowed after it was granted, with what to do when System Settings still shows it on. NookBar asks macOS only when Allow… is pressed; after that, Allow… opens System Settings. Granting a permission enables nothing yet. (ADR-FURL-2026-11-07-001)
- Settings › General › Open at login, with a note and Open System Settings while macOS waits for approval; NookBar never turns it on by itself. (SPEC-FURL-2026-11-07-001)
- Copy Diagnostics also gives the permission states, the Open at login status and how far the welcome window got. (SPEC-FURL-2026-11-07-001)

- Settings › About: NookBar's version, Copy Diagnostics (a plain-text summary of versions, the scanner, displays and the last start, with no names), Open Data Folder, Reveal for a data file NookBar could not read, and Export Logs… for NookBar's own log entries of the last hour, private values hidden. (SPEC-FURL-2026-11-06-001)
- Settings › General › Reset All Settings…: after a confirmation, NookBar's settings go back to their defaults; the language stays. (SPEC-FURL-2026-11-06-001)
- NookBar keeps its data in versioned files in `~/Library/Application Support/com.lucasvu-labs.nookbar`, which only you can read. A file it cannot read is kept aside and named in Settings, and the earlier draft's `settings.json` and `profiles.json` move unread into `Draft-2026-11/` the first time this version runs. After a crash, the next launch logs that the session ended abnormally. Settings a later version adds are kept when an earlier version runs. (ADR-FURL-2026-11-06-002)
- `make measure`: memory, idle CPU and wakeups, and launch time of a Release build against stored budgets, on a test data folder; CI does not run it. (ADR-FURL-2026-11-06-002)
- The models later features build on: item identity, zones and the arrangement planner, `nookbar://` links and rules. Nothing in the menu bar is hidden or moved yet. (ADR-FURL-2026-11-06-001, ADR-FURL-2026-11-06-003)
- NookBar's skeleton for macOS 26 and later: a menu bar agent with no Dock icon and one status item, whose menu has Settings… (⌘,) and Quit NookBar (⌘Q). Quitting, also with SIGTERM, removes the item. (ADR-FURL-2026-11-03-002, ADR-FURL-2026-11-03-003)
- Settings › General › Language: Same as macOS, English or Tiếng Việt, applied when NookBar starts again, with Restart Now or Later. Every interface string is in English and Vietnamese. (ADR-WS-2026-10-22-004)
- One copy of NookBar runs at a time: a copy opened while NookBar runs brings the running copy forward, which opens Settings, and quits. Debug builds started with `-NookBarSecondCopy YES` (`make run-fresh SECOND=1`) run anyway. (ADR-WS-2026-10-23-001)
- NookBarScanner, an XPC service inside the app that will run Accessibility scans outside it. NookBar asks it for its version at launch and keeps running when it does not answer within 2 seconds.
- The development setup of the owner's other Mac apps: `NookBar.xcodeproj` with the local NookBarKit package; Debug builds signed with this Mac's own identity when `Config/Local.xcconfig` names one, so that permissions survive rebuilds; `make check`, `make smoke`, `make snapshots` (the Settings window and the menus in English and Vietnamese, drawn without clicking through them), `make watch` and the debugging targets; CI on every push and pull request to develop and main. (ADR-FURL-2026-11-03-003)

### Changed

- Settings' sidebar lists General, Menu Bar, Permissions and About. Settings › Permissions shows Accessibility as not allowed when NookBarScanner, the part of NookBar that reads menu bar items, is not trusted, and NookBar asks NookBarScanner again when you come back to NookBar; it reads Accessibility every second while a window shows it as not allowed, so a grant is seen at once. (ADR-FURL-2026-11-08-001)
- `make sign-check CONFIG=Release` fails when a file of the Release bundle holds an argument of Debug builds, or when anything but NookBarScanner reads other apps through Accessibility. (SPEC-FURL-2026-11-08-001)

- Reset All Settings keeps the welcome window's progress and what NookBar remembers of permissions. (SPEC-FURL-2026-11-07-001)
- `make snapshots` draws each window as the window server shows it, Liquid Glass included, without any permission, and adds the welcome window's steps and the new Settings states. (SPEC-FURL-2026-11-07-001)

- Settings is one resizable window with a sidebar instead of a tab, and opens at the section and size used last. (SPEC-FURL-2026-11-06-001)
- Logs show an error by its domain and code only, never its message, which can hold a path. (SPEC-FURL-2026-11-06-001)
- NookBar starts again from a fresh skeleton. The earlier Xcode draft, the product idea spec and the first prototype are kept in `docs/reference/` as reading material, and their features return one at a time. (ADR-FURL-2026-11-03-001)
- The minimum macOS is 26 instead of 14. (ADR-FURL-2026-11-03-002 supersedes ADR-FURL-2026-10-21-001)
- The agent configuration follows clarify's: kit references, a project skill and review notes, Claude Code settings and Xcode's MCP server, checked by `make ai-config-check`; Claude Code, Antigravity and Codex load the same `AGENTS.md`. (ADR-FURL-2026-11-03-004 supersedes ADR-FURL-2026-10-29-001)
