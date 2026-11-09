# Changelog

All notable changes to NookBar. Format: [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/); release headings match the `vX.Y.Z` tags. Decisions behind these changes: [DECISIONS.md](DECISIONS.md).

## [Unreleased]

### Added

- The secondary bar: a bar below the menu bar that shows the items of a collapsed zone, or of a group, as their pictures or their apps' icons; a click on an item there shows its zone for a moment, clicks the item for you so that its menu opens in the menu bar, and hides the zone again once the menu closes. It never makes NookBar the active app and closes on a click outside it, a change of Space or display, another app coming forward, or Escape while NookBar is the active app. (ADR-FURL-2026-11-09-001, proposed; SPEC-FURL-2026-11-09-007)
- When the items a click on NookBar's icon would show do not fit beside the front app's menus, the click opens the secondary bar instead of the zone; a second click closes it. On a main display wider than 2560 points where Hidden fits, it stays shown when the zones hide on their own. (SPEC-FURL-2026-11-09-007)
- Settings › Secondary Bar: Show item pictures (off until you turn it on; it needs Screen Recording, and pictures stay in memory only), Show Secondary Bar, groups (an item in a group moves to Hidden, and the group's button counts its items and opens the secondary bar with them; leaving the group moves it back), and spacers of 8, 16, 24 or 32 points. Settings › Widgets: menu bar items of your own with a symbol and a short text that show or hide the hidden items, open the secondary bar or open Settings. They are kept in `layout.json`. (SPEC-FURL-2026-11-09-007)
- Copy Diagnostics gives the secondary bar's line: pictures on or off, how many spacers, groups, members and widgets, and how the last click for you ended, in numbers and case names only. (SPEC-FURL-2026-11-09-007)

- Settings › Menu Bar › Arrangement: the items NookBar read with every zone shown, by zone, each with its zone and, in Visible, Move Left and Move Right. Half a second after a change NookBar shows every zone and moves the items with ⌘-drags that carry its tag, with a second, slower try, then saves the layout; it says what it is moving and why it stopped. Without Accessibility it moves nothing and offers Allow…. (ADR-FURL-2026-11-08-003, proposed)
- NookBar saves the layout as the profile Everyday in `profiles.json`, from readings taken with every zone shown once the menu bar has been the same for 25 seconds, and from your arrangement; it keeps the zone of an app that is not running. (ADR-FURL-2026-11-08-003, proposed)
- A new item goes to the zone you choose for new items, Hidden unless you change it, the next time NookBar reads the menu bar with every zone shown: at launch, when you show every zone, or while it arranges. Without Accessibility it is noted and placed once NookBar may move items. (SPEC-FURL-2026-11-08-003)
- When NookBar's own drags leave the menu bar away from the saved layout, or after a crash, NookBar saves no layout until the menu bar matches again, and Settings offers Restore and Keep This Layout. (SPEC-FURL-2026-11-08-003)
- NookBar does not drag while Zoom is on, the menu bar is hidden, Mission Control or Spotlight is open or the Space is changing, waits up to 2 seconds for an open menu or a mouse in use, and releases a drag that a Space change, an error or quitting interrupts, where it started. (SPEC-FURL-2026-11-08-003)
- While Accessibility is missing, the icon's menu starts with Allow Accessibility…, which opens Settings › Permissions. (SPEC-FURL-2026-11-08-003)
- Copy Diagnostics and the log give the saved layout's counts per zone, the zone for new items, the last arrangement and the drags this session, in numbers and case names only. (SPEC-FURL-2026-11-08-003)

- NookBar hides menu bar items in two zones left of its icon, Hidden and Always hidden: ⌘-drag an item left of a zone's divider to put it there. A click on the icon shows or hides Hidden, an Option-click Always hidden as well, and a right click or a Control-click opens the menu. Each zone hides with its divider and an extension beside it, as long as the main display allows; while a zone shows, its divider draws a faint line and its extension leaves a 16 pt gap. No permission is needed. (ADR-FURL-2026-11-08-002)
- A zone you opened hides again after 5 seconds, or the delay you set from 1 to 60, unless the pointer is in the menu bar or a menu is open; Collapse automatically turns it off. (SPEC-FURL-2026-11-08-002)
- Settings › Menu Bar › Hiding: the icon (NookBar's logo, chevron, ellipsis, lines, sparkles or circle), Show divider lines, Collapse automatically with its delay, Show Hidden Items and Hide Items, and notices when NookBar's items are out of order, one is turned off or one is not in the menu bar yet, when macOS keeps dropping the dividers, when the menu bar has no room for the icon, after an unclean quit, and when a narrower display may keep items in view. Items macOS does not let move show a lock. (SPEC-FURL-2026-11-08-002)
- Every launch starts with every zone shown and hides them again as you left them once NookBar's items are in place; after a crash every zone stays shown. Quitting, also with SIGTERM, SIGHUP or SIGINT, removes NookBar's items within 2 seconds, so no item stays out of view. (SPEC-FURL-2026-11-08-002)
- Copy Diagnostics and the log give the zones' state, the length a zone hides with and the main display's width, and the log gives where NookBar's own items are when they are out of order. (SPEC-FURL-2026-11-08-002)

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

- `make smoke`, `make snapshots`, `make measure` and `make probes` run one at a time on this Mac, whichever checkout they run from: each takes one run lock for as long as its script runs, and one that finds the lock held stops with exit 2 and names the script, checkout and process that hold it. macOS lets the lock go however the script ends. `make lock-check` checks it without opening anything. (SPEC-FURL-2026-11-09-005)

- A reading taken while a zone is collapsed no longer counts as the menu bar changing, and NookBar reads the menu bar once when you show every zone. (SPEC-FURL-2026-11-08-003)
- Debug and measure builds record NookBar's drags and post nothing unless started with `-NookBarDrags post` (`make run DRAGS=post`), so `make smoke`, `make measure`, `make watch` and other copies never post an event; `make sign-check CONFIG=Release` checks the Release bundle holds no drag recorder. (ADR-FURL-2026-11-08-003, proposed)

- NookBar has five status items: its icon, which keeps its place, two dividers and two extensions; it never turns them off, and a reading of the menu bar taken while a zone is collapsed holds no layout. Debug and measure builds on a test data folder give their items names of their own. (ADR-FURL-2026-11-08-002)
- The welcome window's last step says to right-click or Control-click the icon for Settings…, and that a plain click shows or hides the hidden items. (SPEC-FURL-2026-11-08-002)

- Settings' sidebar lists General, Menu Bar, Permissions and About. Settings › Permissions shows Accessibility as not allowed when NookBarScanner, the part of NookBar that reads menu bar items, is not trusted, and NookBar asks NookBarScanner again when you come back to NookBar; it reads Accessibility every second while a window shows it as not allowed, so a grant is seen at once. (ADR-FURL-2026-11-08-001)
- `make sign-check CONFIG=Release` fails when a file of the Release bundle holds an argument of Debug builds, or when anything but NookBarScanner reads other apps through Accessibility. (SPEC-FURL-2026-11-08-001)

- Reset All Settings keeps the welcome window's progress and what NookBar remembers of permissions. (SPEC-FURL-2026-11-07-001)
- `make snapshots` draws each window as the window server shows it, Liquid Glass included, without any permission, and adds the welcome window's steps and the new Settings states. (SPEC-FURL-2026-11-07-001)

- Settings is one resizable window with a sidebar instead of a tab, and opens at the section and size used last. (SPEC-FURL-2026-11-06-001)
- Logs show an error by its domain and code only, never its message, which can hold a path. (SPEC-FURL-2026-11-06-001)
- NookBar starts again from a fresh skeleton. The earlier Xcode draft, the product idea spec and the first prototype are kept in `docs/reference/` as reading material, and their features return one at a time. (ADR-FURL-2026-11-03-001)
- The minimum macOS is 26 instead of 14. (ADR-FURL-2026-11-03-002 supersedes ADR-FURL-2026-10-21-001)
- The agent configuration follows clarify's: kit references, a project skill and review notes, Claude Code settings and Xcode's MCP server, checked by `make ai-config-check`; Claude Code, Antigravity and Codex load the same `AGENTS.md`. (ADR-FURL-2026-11-03-004 supersedes ADR-FURL-2026-10-29-001)

### Fixed

- NookBar no longer says the menu bar has no room for its icon when you switch to a full-screen app's Space: it looks again a second later before it says so. (SPEC-FURL-2026-11-09-002)
- `make snapshots` no longer opens its windows while another copy of NookBar runs, of any build, where they spoiled that copy's checks, such as `make probes`: it stops with exit 2 and names the running copy. (SPEC-FURL-2026-11-09-004)
- `make smoke` stops with exit 2, not 1, while another copy of NookBar runs, as `make snapshots` and `make measure` do, and `make probes` and `make probe-grants` stop before they open any copy, the preflight copy included. The four count only processes named NookBar: a build, `make sign-check`, `make kill` or a shell that only names NookBar's path no longer stops them, and a copy started from its own folder now does. (SPEC-FURL-2026-11-09-006)
