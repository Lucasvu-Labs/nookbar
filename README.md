<p align="center"><img src="docs/brand/nookbar-icon-1024.png" width="128" alt="NookBar app icon"></p>

# NookBar

A native macOS menu bar manager, for macOS 26 and later. NookBar will let you choose which menu bar items always show, which move into a secondary bar and which stay hidden, with quick search, hotkeys, automatic rules and menu bar styling.

Status: slices 1 to 6 of the [product spec](docs/specs/nookbar-v1.md) (foundations; permissions, onboarding and launch at login; reading the menu bar; zones with crash safety; moving items and saving layouts; the secondary bar and clicks for you), not released. It runs as a menu bar agent, one copy at a time, with the NookBarScanner XPC service. Left of its icon it keeps two zones, Hidden and Always hidden, each closed by a divider: ⌘-drag an item left of a divider to put it in that zone. A click on the icon shows or hides Hidden, an Option-click shows Always hidden as well, and a right click or a Control-click opens its menu (Settings…, Quit NookBar); none of it needs a permission. A zone you opened hides again after 5 seconds unless the pointer is in the menu bar or a menu is open. Each zone hides with its divider and an extension beside it, as long as the main display allows ([ADR-FURL-2026-11-08-002](decisions/ADR-FURL-2026-11-08-002-zones-hide-with-a-divider-pair-checked-through-appkit.md)); while a zone shows, its divider draws a faint line and its extension leaves a 16 pt gap. Every launch starts with every zone shown and hides them again as you left them once NookBar's items are in place; after a crash they stay shown, and quitting, also with SIGTERM, SIGHUP or SIGINT, removes NookBar's items, so no item stays out of view. When NookBar's items are out of order, one is turned off or macOS has not placed them yet, it shows every zone and says so in Settings. The first time it runs, a welcome window shows what NookBar is and where its icon is, offers Accessibility and Screen Recording and Open at login, and shows where Settings are. When the items a click on the icon would show do not fit beside the front app's menus, the click opens the secondary bar instead: a bar below the menu bar with those items, as their pictures or their apps' icons, which never makes NookBar the active app; a click on an item there shows its zone for a moment, clicks the item for you with a tagged click, so that its menu opens in the menu bar, and hides the zone again once the menu closes ([ADR-FURL-2026-11-09-001](decisions/ADR-FURL-2026-11-09-001-delegated-clicks-from-eventdragger-after-a-lease.md), proposed). Settings is a resizable window with a sidebar: General (Open at login, Language, Reset All Settings…), Menu Bar (Hiding: the icon's style, Show divider lines, Collapse automatically with its delay, Show Hidden Items and Hide Items, and what keeps a zone from hiding; then the items NookBar read from the menu bar, left to right, each with its app, whether it is named, a system item or known only by its place, and a lock on items macOS does not let move; when and how fast it read them, with Read Again; the arrangement: the items by zone, each with its zone and, in Visible, Move Left and Move Right, the zone for new items, what NookBar is moving, and Restore and Keep This Layout while the layout is unsettled; whether a layout could be saved now and why not; and a note with Allow… while Accessibility is not allowed), Secondary Bar (Show item pictures, which needs Screen Recording and keeps pictures in memory only, Show Secondary Bar, groups whose items wait in Hidden behind a button that counts them and opens the bar with them, and spacers of 8 to 32 points), Widgets (menu bar items of your own that show or hide the hidden items, open the secondary bar or open Settings), Permissions (Accessibility and Screen Recording, each with its state, purpose, Allow… and Open System Settings) and About (version, Copy Diagnostics, Open Data Folder, Export Logs…, Show Welcome). With Accessibility, NookBar reads the menu bar's items through NookBarScanner, read-only, when it starts, when an app opens or quits, when displays change, when you show every zone, on Read Again and once more 25 seconds later, never on a timer. Settings › Menu Bar › Arrangement then lists the items by zone: pick a zone for an item, or move it left or right in Visible, and half a second later NookBar shows every zone and moves the items with ⌘-drags that carry its tag, then saves the layout as the profile Everyday in `profiles.json` ([ADR-FURL-2026-11-08-003](decisions/ADR-FURL-2026-11-08-003-moves-by-tagged-drags-and-layouts-from-full-readings.md), proposed). It also saves the layout from readings taken with every zone shown once the bar has been the same for 25 seconds, puts a new item in the zone you chose for new items (Hidden unless you change it) the next time it reads the bar with every zone shown, refuses to drag while Zoom is on, the menu bar is hidden, Mission Control or Spotlight is open or the Space is changing, waits for an open menu or a mouse in use, and releases a drag that a Space change, an error or quitting interrupts. When its own drags leave the bar away from the saved layout, it saves nothing until the bar matches again and offers Restore and Keep This Layout. While Accessibility is missing, the icon's menu starts with Allow Accessibility…. NookBar keeps versioned data files in its data folder (`settings.json`, `profiles.json`, and `layout.json` for spacers, groups and widgets), and the next launch after a crash logs that the session ended abnormally. NookBarCore holds what later features build on (item identity, the arrangement planner, drag points and safety, profiles, `nookbar://` links, rules). The features come back one spec at a time; the earlier Xcode draft and the first prototype are reading material in [docs/reference](docs/reference/README.md) ([ADR-FURL-2026-11-03-001](decisions/ADR-FURL-2026-11-03-001-fresh-skeleton-draft-as-reference.md)). [CHANGELOG.md](CHANGELOG.md) lists what is there, and [DECISIONS.md](DECISIONS.md) the decisions behind it.

## Development

You need Xcode 27.1 on macOS 26.6 or later. Open `NookBar.xcodeproj` and run the **NookBar** scheme, or run `make run`. The Makefile uses Xcode even when `xcode-select` points at the Command Line Tools.

To try changes while you make them, run `make watch` in Terminal instead of running the scheme: each time you save a file the app is built from, it builds the app again and reopens it, and the terminal shows the errors macOS and SwiftUI report for it and the path of a crash report. Ctrl-C stops the app and the watch. `make smoke` opens the Debug build on a temporary data folder for about a minute and checks that it runs as an agent, adds its status item, keeps `session.lock`, opens the welcome window on a first launch and keeps it when another copy hands over, reads its permissions and the Open at login status without asking for either, gets an answer from NookBarScanner, reads the menu bar through it and finds its own icon, dividers and extensions there, reads it again after another copy opens and quits and after NookBarScanner is killed, redacts private values in its log, places its five items in order, collapses its zones with the hidden pair's right item against the icon and its left item out of view, keeps every zone shown after `kill -9` of a copy with its zones collapsed, quits on SIGTERM, SIGHUP and SIGINT within 2 seconds after removing its items, reports a session that ended with `kill -9`, and comes back after Restart Now, without touching the real data folder. Every copy it opens records its drags instead of posting them (`-NookBarDrags record`, Debug and measure builds only), the first copy saves the layout as Everyday in `profiles.json`, and the copy after `kill -9` finds the bar as saved and clears the unsettled layout. Each test data folder gives NookBar's items autosave names of their own, since macOS remembers a name's place for the login session. `make snapshots` draws each Settings section, state and question, the arrangement's states among them, and each step of the welcome window, as the window server shows them, and writes the menus as text, with and without Allow Accessibility…, in English and in Vietnamese, into `build/snapshots/`, so a change to the interface can be checked without clicking through it. `make measure` measures a Release build's memory, idle CPU and wakeups and its launch time against `scripts/measure-budgets.txt`.

### Data

NookBar keeps its data in `~/Library/Application Support/com.lucasvu-labs.nookbar`, a folder only you can read (mode 0700, files 0600): `settings.json`, which also remembers how far the welcome window got, per permission whether NookBar asked for it and saw it granted, and whether the layout is unsettled, and `profiles.json`, the saved layout (the profile Everyday with each item's zone, by its key, never its position), and later rules and layouts, each with a `schemaVersion`. A file NookBar cannot read is kept as `<name>.unreadable-<date>.json`, five per name, and Settings › About names it and can reveal it. The earlier draft's `settings.json` and `profiles.json` move unread into `Draft-2026-11/` there the first time this version runs. `session.lock` exists while NookBar runs. Debug builds and the measure build take another folder with `-NookBarDataFolder <path>`; tests, `make smoke` and `make measure` always do ([ADR-FURL-2026-11-06-002](decisions/ADR-FURL-2026-11-06-002-versioned-data-files-and-test-folders.md)).

### Permissions

NookBar asks for Accessibility or Screen Recording only when you press Allow… in the welcome window or in Settings › Permissions, beside what each one is for. It reads them with checks that never show a prompt, and once it has asked, Allow… opens the permission's pane in System Settings instead, since macOS asks only once ([ADR-FURL-2026-11-07-001](decisions/ADR-FURL-2026-11-07-001-permissions-asked-on-the-users-press.md)). macOS applies Screen Recording the next time NookBar starts. NookBarScanner, which reads the menu bar, needs no grant of its own: macOS checks NookBar's. Settings shows Accessibility as not allowed when NookBarScanner says it is not trusted, and while Settings or the welcome window shows Accessibility as not allowed, NookBar reads it every second, so a grant is seen at once. Open at login uses macOS's own login item for NookBar and turns on only when you turn it on. Debug and measure builds take `-NookBarOnboarding show` or `skip` to show or skip the welcome window for one launch; `make smoke` and `make measure` use it, and no test or script asks for a permission or registers a login item.

### Languages

NookBar speaks English and Vietnamese (ADR-WS-2026-10-22-004). It follows the language macOS gives it, or the one picked in Settings › General › Language, which takes effect when NookBar starts again. `NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings` holds the interface strings with their Vietnamese; the app target has its own `Localizable.xcstrings` and `InfoPlist.xcstrings`.

When you add or change interface text, run `make strings` to add the new strings to the catalogs, then give each one its Vietnamese and mark it reviewed; `make strings-check` (part of `make check`) fails until every string has one. `make run-fresh LANG=vi` opens the Debug build in Vietnamese for that start only.

### Signing local builds

`Config/Signing.xcconfig` signs the Debug builds (`make build`, `make run`, `make watch`, `make test` and ⌘R) ad hoc unless `Config/Local.xcconfig` names a code-signing identity of this Mac. That file is not committed, and holds one line:

```
CODE_SIGN_IDENTITY = <the identity's name>
```

`security find-identity -v -p codesigning` lists the identities; a self-signed certificate made in Keychain Access works, such as the one clarify and switchboard use. macOS ties the Accessibility and Screen Recording permissions to the app's signature, so a build signed this way keeps them, while an ad hoc build loses them at every rebuild. If you granted them to an ad hoc build before, macOS keeps that build's code hash and turning NookBar on in System Settings does nothing (tccd logs "Failed to match existing code requirement"): run `make reset-permissions` once, then grant them again. Debug builds turn the Hardened Runtime off, because with it on macOS refuses the Debug build's own `NookBar.debug.dylib` when a self-signed identity, which has no Team ID, signs it. Release builds keep the Hardened Runtime and stay ad hoc until a Developer ID team exists ([ADR-FURL-2026-11-03-003](decisions/ADR-FURL-2026-11-03-003-project-layout-signing-and-tooling.md)).

### Commands

| Command | What it does |
| :--- | :--- |
| `make build` | Builds the Debug app with NookBarScanner |
| `make release` | Builds the universal Release app, with the Hardened Runtime |
| `make run` | Builds the app and opens it; the Debug build records its drags and moves no item unless you add `DRAGS=post` |
| `make run-fresh` | Quits the Debug build and opens it again; `LANG=vi` or `LANG=en` picks the language for that start, `SECOND=1` starts it next to another copy, `DRAGS=post` lets it move items |
| `make kill` | Quits the Debug build, never another copy of NookBar |
| `make watch` | Builds and reopens the app each time you save, until Ctrl-C; it records its drags and moves no item |
| `make smoke` | Opens the Debug build and checks its agent, single-copy, welcome window, XPC, zones, saved layout, crash, restart and quit behavior; no copy posts an event |
| `make snapshots` | Draws the Settings and welcome windows (PNG with its text) and lists the menus, in English and Vietnamese, into `build/snapshots/` |
| `make measure` | Builds a Release build for this Mac with a test data folder and measures memory, idle CPU and wakeups, and launch time against `scripts/measure-budgets.txt`, and checks that it reads the menu bar only on events (`build/measure/summary.txt`); it posts no event; not in CI |
| `make test` | Runs the NookBarKit tests through the NookBar scheme, as CI does |
| `make package-test` | Runs the same tests with SwiftPM alone |
| `make test-one FILTER=x` | Runs only the tests whose name matches `x` |
| `make coverage` | Runs the tests with a coverage report per file |
| `make lint` | `swift-format lint --strict` across `NookBar/`, `NookBarScanner/` and `NookBarKit/` |
| `make format` | Formats the same sources in place |
| `make strings` | Adds the interface strings of the last build to the String Catalogs |
| `make strings-check` | Checks that the catalogs match the code and have a reviewed Vietnamese translation for every string |
| `make ai-config-check` | Checks the agent configuration (`.claude/`, `.agents/`, `.agent-kit/`, `.mcp.json`) |
| `make check` | Runs `lint`, `test`, `strings-check` and `ai-config-check` |
| `make logs`, `make logs-recent` | Streams NookBar's logs, or shows the last 30 minutes (`LAST=2h` for more) |
| `make sign-check` | Shows who signed the app and NookBarScanner, and how; `CONFIG=Release` also checks that the release has the Hardened Runtime, both architectures, no Debug-only argument and no Accessibility call outside NookBarScanner |
| `make bundle-tree` | Lists what the app bundle contains |
| `make probes` | Measures the S0 gates of `docs/specs/nookbar-v1.md` on this Mac into `build/probes/` (`PROBE=G1,G2` picks gates); it drags and clicks NookBar's own items and presses keys that reach the frontmost app, so keep the mouse and keyboard free while it runs. `PROBE=G10` runs only when named: it measures how macOS lays out collapsed zones while you bring other apps to the front when it asks |
| `make probe-grants` | Asks macOS once for Accessibility and Screen Recording for the Debug build, which `make probes` needs |
| `make reset-permissions`, `make reset-data` | Forget NookBar's permissions, or move its data and defaults to the Trash |
| `make clean` | Removes the build output |

## Layout

| Path | Contents |
| --- | --- |
| `NookBar/` | App target: entry point, composition root, entitlements, assets and String Catalogs |
| `NookBarScanner/` | XPC service that reads other apps' menu bar items through Accessibility, outside the app |
| `NookBarKit/` | Swift package: `NookBarCore`, `NookBarPlatform`, `NookBarUI`, `NookBarScannerInterface`, `NookBarStorage`, `NookBarScanning` (the service's reads) and their tests |
| `Config/` | Signing settings for local builds |
| `scripts/` | `watch.sh`, `smoke.sh`, `snapshots.sh`, `measure.sh` with its budgets, `check-release-bundle.sh`, and the agent config and decision checks |
| `docs/architecture.md` | Modules, processes and the rules between them |
| `docs/specs/` | The product spec (`nookbar-v1.md`): requirements, feasibility gates and slice order |
| `docs/reference/` | The first prototype and the earlier Xcode draft, kept for reading |
| `docs/brand/` | Logo and icon files |

## Documentation

- [Architecture](docs/architecture.md)
- [Decisions](DECISIONS.md)
- [Changelog](CHANGELOG.md)
