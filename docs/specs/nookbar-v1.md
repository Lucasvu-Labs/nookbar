# NookBar product specification, version 1

Draft of 2026-11-03. This spec says what NookBar does. Each feature is built from it in slices, and each slice has its own spec in the agent kit's plans folder that adds the checks. The draft's idea spec, kept for reading in `docs/reference/draft-2026-11/docs/specs/`, explains intent only.

## 1. Scope

- **Parity with the draft.** NookBar matches the frozen draft in `docs/reference/draft-2026-11/`. That means every requirement of its matrix (HIDE, BAR, SEARCH, RULE, PROF, STYLE, AUTO) and the 23 features it built beyond the matrix, with the partial ones finished (owner, 2026-11-03).
- **Last in the plan.** What the draft never built comes last:
  - Compatibility mode (HIDE-13), decided after S0;
  - the AppleScript trigger (RULE-14);
  - keyboard-only menu bar navigation (SEARCH-07);
  - per-display behaviour beyond one shared in-bar state (HIDE-09).
- **Platforms.** macOS 26.0 and later; built and measured on macOS 27.2 with Xcode 27.1.
- **Not in version 1.** The Mac App Store, iCloud sync, automatic updates (they belong to the release spec), an Icon Composer icon, and telemetry.

## 2. How to read this spec

- **IDs.** The draft's IDs stay (HIDE-03). New requirements continue the prefix (HIDE-16). The foundations use SCAN, DATA, PERM, SETT, LOGIN, ONB, DIAG and PERF. An ID never changes and is never reused.
- **Levels and examples.** MUST, SHOULD and MAY have their usual meaning. Examples read Given, When, Then; `(neg)` marks something that must not happen.
- **The line under each requirement** gives:
  - **Draft**: what the draft had, in the research's words;
  - **Check**: how a command proves it. `unit` means tests with fakes, `snapshot` means `make snapshots`, `smoke` means `make smoke` on the Debug build, and `measure` means a timed or counted run. `owner` appears only for what no command can do, such as granting a permission;
  - **Gate**: what the S0 spike must prove first (section 4).
- **Slice specs.** A slice spec may sharpen a requirement here: split it, give a number to an open value, or replace an example. It records the change and updates this file in the same change.
- **Decisions win.** Where this spec and an accepted record in `DECISIONS.md` disagree, the record wins until a new one replaces it.
- **The research.** This spec comes from eight area studies and an adversarial check against the macOS 27 SDK and this Mac (2026-11-03). Their findings are in section 7; the study notes themselves stay outside the repository.

## 3. Product rules

1. **No item is left out of view.** NookBar never leaves an item out of view: quitting, SIGTERM or a crash leaves every item shown, and every launch starts with every zone shown (HIDE-16, HIDE-17).
2. **Identity, not process.** Items are told apart by identity, never by process. Since macOS 26 Control Center hosts every status item, and on macOS 27 the Window Server draws the bar. No layout, profile, rule or shortcut is saved while it names an item known only by position (HIDE-18, HIDE-19, ADR-FURL-2026-11-06-001).
3. **Tagged events.** Every synthetic event NookBar posts carries one fixed tag defined in NookBarCore (HIDE-29), and NookBar ignores events that carry it.
4. **Private calls behind an adapter.** Private macOS calls stay behind one NookBarPlatform adapter with a public fallback, and are listed in section 6. Nothing in NookBarUI names them (HIDE-21).
5. **Permissions on demand.** NookBar asks for a permission only when the user turns on the feature that needs it, after saying why. Everything that does not need it keeps working (PERM-01 to PERM-03, HIDE-30).
6. **Only NookBar's own settings.** NookBar changes no setting outside its own. The one exception is the two spacing keys that ADR-FURL-2026-11-03-005 allows on the user's action.
7. **Approved shell commands only.** A shell-command rule runs only with an approval for its exact command, as `zsh -f` with a fixed environment (RULE-11, RULE-12, ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006).
8. **No personal data in logs.** Logs and diagnostics hold no item titles, queries, rule names, commands or other personal data (DIAG-03, SEARCH-11).
9. **Two languages.** Interface text is English in the code, with a reviewed Vietnamese translation (ADR-WS-2026-10-22-004).
10. **Checked without the owner's hands.** Every feature is checked by commands: unit tests with fakes, `make snapshots` for each window and menu state, and `make smoke` on the running Debug build.

## 4. Feasibility gates: the S0 spike

The owner grants Accessibility and Screen Recording to the Debug build and quits conflicting menu bar managers while S0 runs (owner, 2026-11-03). The Debug build is signed with this Mac's own identity, so the grants survive rebuilds. S0 adds no product feature: it measures on this Mac, writes the results into its spec, and updates the gated requirements. A slice whose requirements carry a gate starts after S0 reports on that gate.

S0 measured on 2026-11-04 with `make probes`, on macOS 27.2 (26B123), with a 2560 pt main display and the 1512 pt built-in display with its notch. The Debug build was signed with this Mac's own identity. S0 dragged, clicked and killed only its own items and those of a helper process, which runs the same executable and has NookBar's bundle; it read other apps' items and posted no event at them. G8's two tagged key presses reached the frontmost app as plain keys. The result files stay in `build/probes/`.

| Gate | Question | Result | Requirements that wait for it |
|---|---|---|---|
| G1 | What is the longest NSStatusItem length macOS 27.2 accepts, and does a divider at that length still push the items on its left off screen? | Partly. One divider moves the items on its left by its own length up to 1200 pt on the 2560 pt display (1264 pt in one run); macOS drops a longer divider, and the items come back. AppKit reads back any length and only warns above 10 000 pt. Two 1200 pt dividers push an item off the 2560 pt display, while the 1512 pt display still shows the item: a length hides items per display. | HIDE-01, HIDE-02, HIDE-04 to HIDE-07, HIDE-31, BAR-06, PROF-02, RULE-09 |
| G2 | Does a tagged synthetic ⌘-drag move another app's item? Which permission does posting need? | Yes, for the helper's item: a tagged ⌘-drag of 20 moves in 120 ms moved it across another item and back, and Accessibility showed the new order 0.07 to 2.2 s after the release over six runs; in the one run where the tap also saw untagged mouse events, not S0's, only a drag held 300 ms moved it. Posting worked with Accessibility granted: `CGPreflightPostEventAccess` was false before the grants and true after them, and no post was tried without them. The dragged item belonged to the helper, which has NookBar's bundle; no other app's item was dragged. | HIDE-01, HIDE-07, HIDE-08, HIDE-14, HIDE-15, BAR-06, PROF-02, PROF-07, RULE-09 |
| G3 | What does the accessibility extras menu bar list on macOS 27.2: one element per item, with frames, titles, identifiers and an owning bundle? | Yes: one element per item, with its frame, under the pid of the app that owns it (8 apps, 10 items, 11 while the microphone indicator showed). Only 2 have a name, 1 a title and 1 a description; 6 have an empty title, and none has an identifier. MenuBarAgent's items (the clock, Control Center, Now Playing, the privacy indicators) are unnamed `AXGroup` elements. NookBar's own items carry the identifiers it set, under its own pids. | HIDE-18, HIDE-19, SCAN-01 to SCAN-03, SEARCH-02, PROF-01 |
| G4 | Which signal says that a menu is open: a window at the pop-up menu level, or an accessibility notification? | Both, on the helper's item. AXPress (which returns in 78 to 120 ms) and a tagged click each opened its menu. `kAXMenuOpenedNotification`, from an observer on the helper's pid, came 46 to 147 ms after the action, and a window at level 101 (`kCGPopUpMenuWindowLevel`) showed 67 to 173 ms after it, over four recorded runs. `kAXCancelAction` closed the menu. | HIDE-04, BAR-03, BAR-13 |
| G5 | After `kill -9`, do NookBar's dividers disappear and every item show again? | Yes. Two 1200 pt dividers of the helper pushed an item off the main display; 0.22 to 0.55 s after `kill -9` of the helper, over six runs, the item was back and none of the helper's items was left. | HIDE-16, HIDE-17 |
| G6 | Does MenuBarAgent accept NookBar's MenuBarClientCore assertion from an ad hoc build, and later from a Developer ID build? | No (re-tested 2026-11-16 on macOS 27.2 `26B123`). MenuBarClientCore loads; the configuration takes `[NSNumber]` raw values (`0...8` via `Zones.allowedRawValues(from:)`) alongside bundle identifiers, and MenuBarAgent still hides Spotlight (`com.apple.MenuBarAgent`) under `MBAssessmentModeAssertion`. `HIDE-20` is rejected for shipped builds (`ADR-FURL-2026-11-21-003`). | HIDE-20, HIDE-21, PROF-10 |
| G7 | Can ScreenCaptureKit capture a display's menu bar (`includeMenuBar`, `captureImage(in:)`) at pixel scale? | Yes. `captureImage(in:)` captured each menu bar at scale 2 (2560 × 30 pt as 5120 × 60 px, 1512 × 33 pt as 3024 × 66 px), and the probe's red item was in the picture. Right after another item moved, the picture can show an item away from the frame Accessibility last gave, and a display that is not the active one draws its menu bar dimmed, so its pictures show items paler. | BAR-02, RULE-08, STYLE-06 |
| G8 | Do Carbon hotkeys register and fire on macOS 27.2 without a permission? | Yes, for a real press: `RegisterEventHotKey` (exclusive) and `InstallEventHandler` return `noErr`, with no prompt, and the owner's one press of ⌃⌥⇧⌘K ran the handler once. The build held Accessibility, Screen Recording and listen access, so a run with no permission at all is not measured. A synthetic press never fires it, whether the modifiers come as flags or as key events of their own: the keys pass as plain keys. | SEARCH-01, SEARCH-05, SEARCH-06, SEARCH-08, HIDE-11 |
| G9 | Do global mouse and scroll monitors work without Input Monitoring? Where can an overlay window sit relative to the Window Server's Menubar window? | Yes for the overlay, and yes for the monitors with listen access, which `CGPreflightListenEventAccess` and `IOHIDCheckAccess` reported while the owner had turned on only Accessibility and Screen Recording; without listen access is not measured. A global and a local monitor together got all 15 tagged moves and scrolls on NookBar's item in four of six runs, 14 in one and 16 in another, the global one 9 to 12 of them. A mouse-transparent window at level 24 sits right behind its display's Menubar window, and the menu bar draws its titles and items over it. | HIDE-03, STYLE-01 |
| G10 | Where does macOS put the items left of NookBar's collapsed pairs, while the pairs grow and once they have, and does a divider that just fills the room hide them better? | Measured on 2026-11-09 (SPEC-FURL-2026-11-09-002, `make probes PROBE=G10`, the owner watching) with the probe's five items in NookBar's order and the helper's item on their left, in Antigravity, Claude, Chrome and Xcode, whose menus end at x 338, 396, 623 and 732 on the 2560 pt display: with both items of each pair at 1080 pt, or at 1200 pt, the helper's item left the picture and Accessibility, the icon stayed where it was and macOS drew nothing else. A Hidden divider sized to the room between the Hidden extension and the app menus, less 8 pt (and less its window's 16 pt), was dropped, and macOS drew its own chevron button, an 18 pt `AXButton` of MenuBarAgent. During the 220 ms spring the helper's item moved, from x 1908 to 1840 and 1030 in Xcode, before it left view. An app whose menus reach past x 900, and a MenuBarAgent item left of the pairs, were not measured. | HIDE-10, HIDE-27, HIDE-31 |
| G11 | Which lengths of the collapsed Hidden pair hide the items on its left on the menu bar of both displays at once, whichever display is in use? | Measured on 2026-11-20 (SPEC-FURL-2026-11-19-005, `make probes PROBE=G11`, four runs with the owner's clicks; the 2560 pt LG as the main display, the 1512 pt built-in display with its notch right of it). With the LG in use (Claude in front, menus to x 396; three runs alike), a pair whose right item is 637 pt and left item 1080 pt (C1), 1080 and 637 (C2) or 637 and 1150 (C10) hid the helper's item on both bars, the icon in place and NookBar's order check clean, while NookBar's own 1080/1080 hid it on the LG only: the built-in bar dropped that pair. With an uneven pair and the LG in use, MenuBarAgent drew its « on the LG's bar (C1, C2, C10, and the shared 800 and 850), never with 1080/1080; the probe recorded no AppKit frames. With the built-in display in use (Finder in front), C1, C2 and C10 hid it on both bars too, and NookBar's own 637/637 on the built-in bar only; there NookBar's order check read the pair's long item as dropped. No shared length hid it on both bars: 700/700 on the built-in bar only, 750/750 on neither, 800 and 850 on the LG only, the built-in bar dropping a pair once both its items passed about 700 pt (runs 2 and 3). Verdict: partial. Measured again on 2026-11-20 after SPEC-FURL-2026-11-20-001 (run 6; the LG in use with Claude in front, then the built-in display with Finder in front): NookBar's own uneven pair hid the helper's item on both bars with either display in use, with Always hidden empty (C0), holding items (Pb) and collapsed alone while Hidden showed (H), the icon in place and NookBar's order check clean, its long item set aside on the built-in bar; C1, C2 and C10 passed again. Verdict: yes (finding 39). | HIDE-09, HIDE-23, HIDE-31 |
| G12 | Can NookBar turn a shown zone's extension off and on again, and find it back beside its divider every time, so that the 16 pt gap beside a shown zone's divider goes (ADR-FURL-2026-11-19-001, findings 18 and 19)? | No (measured 2026-11-21, SPEC-FURL-2026-11-21-002, `make probes PROBE=G12`, macOS 27.2, the 2560 pt LG as the main display). In 50 cycles the extension came back beside its divider each time, 107 ms after it was turned on at the median and 118 ms at most, and with it off the divider met the icon with no gap. In the first cycle where another app's item came and went while the extension was off, macOS put the extension back at the left end of the status items, 145 pt left of its divider, and it was still there 2 s later. NookBar's defaults were as before the run, and Control Center kept no key naming the probe's items | None: the gap stays, and the Arrow fills it (ADR-FURL-2026-11-19-001) |

## 5. Requirements

### Foundations: scanning, data, permissions, Settings, login, onboarding, diagnostics, performance

What every feature stands on. NookBarScanner reads other apps' items in its own process so that a hanging app cannot freeze NookBar; the store versions every file it writes; permissions are asked only when a feature needs them; Settings grows one section per feature; performance budgets are numbers taken from a measured baseline, not claims.

- **SCAN-01** [MUST] NookBar reads other apps' Accessibility elements only inside the NookBarScanner XPC service; the app process makes no blocking Accessibility call into another app on the main actor.
  - Given Accessibility is granted and 40 apps run, When NookBar reads the menu bar, Then the app sends one scan request to NookBarScanner and the service makes the AX calls.
  - (neg) Given NookBarPlatform sources, When the boundary test scans them, Then any AXUIElementCopyAttributeValue or AXUIElementCreateApplication outside the scanner module fails the test.
  - Draft: implemented (scan only; the draft also read AX in the app: IconCapture.swift:121, PointerEvents.swift:68 and AXObserver in the click path). Gate: G3.
- **SCAN-02** [MUST] WHEN the app asks for a scan, NookBarScanner sets a 100 ms messaging timeout on every Accessibility element it reads, stops starting new reads after a 500 ms deadline and replies with what it has; the app waits at most 1 s for a scan reply and 2 s for the version handshake. An app that answers `kAXErrorCannotComplete` before the timeout runs no Accessibility server and has no extras bar, one that answers it at the timeout timed out, and an app the deadline cuts off is not reached, its elements read so far dropped (slice 3, finding 14).
  - Given one app never answers Accessibility, When a scan of 30 apps runs, Then the reply arrives within 700 ms with that app marked timedOut and the other 29 read.
  - (neg) Given the service sleeps past 1 s, When the app scans, Then the call returns unreachable at 1 s and the app does not block or crash.
  - Given a cold service launch by launchd, When the first scan runs, Then it is not reported unreachable merely because launch took 300 ms.
  - Draft: implemented with 500 ms server budget, 250 ms messaging timeout, 600 ms client timeout (ScannerServiceClient.swift, NookBarScannerProtocol.swift). Gate: G3.
- **SCAN-03** [MUST] WHEN NookBarScanner times out, is interrupted, crashes or is missing, NookBar keeps running, shows the scanner as not answering, keeps the last complete snapshot marked stale, saves no layout from stale or partial data and hides nothing new because of it.
  - Given the service is killed mid-scan, When the connection is interrupted, Then the app logs scanner unreachable, marks the snapshot stale and the next Read Again launches the service anew.
  - (neg) Given the last scan was partial because two apps timed out, When the user rearranges, Then no layout file is written (ADR-FURL-2026-11-06-001: no saving while items are known only by position).
  - Draft: partial (health shown in About and Advanced; draft text said 'the app reads items itself', contradicting SCAN-01). Gate: G3.
- **SCAN-04** [MUST] NookBarScanner's reply lists every requested app, by process ID, with an outcome (read, noExtrasBar, timedOut, notTrusted, refused, notReached, failed) and its elements (frame, title, description, identifier), as NSSecureCoding classes with an allow-list, at most 512 elements and 256 characters per string. NookBar asks about the regular and accessory apps whose bundle is an app or that have none, NookBar included: background-only apps, app extensions and XPC services show no status item (slice 3, finding 16). A process with no bundle is asked about only when it has no bundle identifier either: macOS 27.2 lists an XPC service that Launch Services knows by its bundle identifier alone, such as WebKit's web content process, as a UI element with no bundle, and one that WebKit had suspended timed out on every scan of 2026-11-20 (SPEC-FURL-2026-11-20-004). Settings › Menu Bar names the apps that timed out, by the names macOS shows, when one to three distinct names remain, and otherwise says that some apps did not answer in time; the names never reach the log, a scan's line or Copy Diagnostics.
  - Given Accessibility is not granted to the service, When a scan runs, Then every app comes back notTrusted and the Permissions pane says so.
  - (neg) Given an app publishes a 10 MB title, When it is scanned, Then the string is cut to 256 characters and the reply stays under the cap.
  - Draft: partial (elements only; no per-app outcome; no caps).
- **SCAN-05** [SHOULD] NookBar retries a failed scan at most once per request and, after 3 consecutive failures, stops retrying on its own until the user presses Read Again or a screen or app-launch event arrives.
  - Given the service crashes on every call, When 3 scans fail, Then the next automatic scan is skipped and the log shows one 'scanner unreachable' line, not one per attempt.
  - (neg) Given one failure, When the next event arrives, Then NookBar tries again (no permanent give-up).
  - Draft: missing.
- **SCAN-06** [MUST] NookBarScanner reports whether it is itself trusted for Accessibility, and the Permissions pane shows the state of the process that makes the AX calls. On macOS 27.2 tccd attributes the scanner's checks to NookBar.app, so one grant covers both (slice 3, finding 14). The pane shows Accessibility as not allowed while the scanner's last answer says it is not trusted, naming the scanner when NookBar's own check says granted, asks the scanner again when NookBar becomes active in that state, and follows NookBar's own check until the scanner first answers.
  - Given the app is trusted but the service is not, When Settings opens Permissions, Then Accessibility shows Not allowed with the service named as the missing part.
  - (neg) Given the service answers notTrusted, When the app's own AXIsProcessTrusted is true, Then the pane does not show Allowed.
  - Draft: missing (draft assumed 'Accessibility granted to the app' suffices).
- **SCAN-07** [SHOULD] NookBar sets a code-signing requirement on its connection to NookBarScanner before resuming it. Until a Developer ID team signs NookBar, every build is ad hoc or signed with this Mac's own identity, so the requirement names the service's identifier only (slice 3).
  - Given the service binary is replaced by an unsigned one, When the app connects, Then the connection is invalidated and the app treats the scanner as unreachable.
  - (neg) Given an ad hoc Debug build, When the app connects, Then the requirement names only the identifier, so Debug builds still work.
  - Draft: missing.
- **SCAN-08** [MUST] NookBar scans on events (launch, display change, an app launching or quitting after a 500 ms debounce, a user request, Accessibility being granted, NookBar becoming active while only the scanner says it is not trusted, a Space change after which the main menu bar shows while a notch move waits to be tried again (`SPEC-FURL-2026-11-21-006` R3), and a settle scan 25 s after a scan that follows a change or finds a different set of items, at most twice in a row and never while the scanner is not trusted) and never on a timer. macOS posts no NSWorkspace launch or terminate notification for an app that is a UI element, so NookBar watches `runningApplications` with key-value observing (slice 3, finding 15).
  - Given NookBar idles for 60 s with nothing changing, When the log is read, Then no scan was requested in that time.
  - (neg) Given 10 apps quit within 300 ms, When the debounce ends, Then one scan runs, not ten.
  - Draft: partial (draft rescanned a few times after launch and on Read Again; RULE-01 polls elsewhere).
- **DATA-01** [MUST] NookBar keeps each kind of data as one JSON file in ~/Library/Application Support/com.lucasvu-labs.nookbar/ through one store, and every file carries an integer schemaVersion.
  - Given a fresh install, When NookBar saves settings, Then settings.json holds schemaVersion 1 and every known field.
  - (neg) Given a file with a schemaVersion newer than the app knows, When NookBar starts, Then it is quarantined, not parsed with defaults and overwritten.
  - Draft: implemented without schemaVersion (settings.json, profiles.json, rules.json, layout.json, rule-log.json, session.lock).
- **DATA-02** [MUST] NookBar writes every data file atomically and serialized per file, and saves a changed setting after a 300 ms quiet period, never on a timer and never when nothing changed.
  - Given the process is killed during a save, When NookBar restarts, Then the file is either the old or the new complete version.
  - (neg) Given idle for 60 s, When the data folder is inspected, Then no file was written.
  - Draft: implemented (Data.write(.atomic), lock per file; rule log capped at 200).
- **DATA-03** [MUST] WHEN a data file cannot be decoded, NookBar moves it to <name>.unreadable-<stamp>.json, starts with defaults, never overwrites the moved copy, keeps at most the 5 newest per name and tells the user once in Settings.
  - Given layout.json contains truncated JSON, When NookBar starts, Then it shows every zone, saves no layout until a complete scan, and Settings shows 'layout.json could not be read; kept as ...'.
  - (neg) Given a 6th corrupt copy, When NookBar quarantines it, Then the oldest copy is removed and no readable data file is touched.
  - Draft: implemented (JSONFile.read, one test; log only, no user notice).
- **DATA-04** [MUST] NookBar creates its data folder with mode 0700 and its files with 0600, and repairs looser modes it finds at launch.
  - Given a new install, When NookBar saves, Then the folder is drwx------ and settings.json is -rw-------.
  - (neg) Given a folder that is drwxr-xr-x from the draft, When NookBar starts, Then it is set to 0700 and the repair is logged without paths.
  - Draft: missing (tracking claimed it; the code writes with default modes; owner's Mac shows drwxr-xr-x and -rw-r--r--).
- **DATA-05** [MUST] NookBar never parses a data file without a schemaVersion as current data; it moves it once into a Draft-2026-11 subfolder, leaves it unread and starts with defaults.
  - Given the owner's existing settings.json and profiles.json from the draft, When the new NookBar first saves, Then both are in Draft-2026-11/ and untouched in content.
  - (neg) Given a legacy rules.json with HMAC approvals, When NookBar starts, Then no rule from it runs.
  - Draft: new.
- **DATA-06** [MUST] NookBar writes session.lock when it starts and removes it on quit and on SIGTERM; WHEN it finds the file at launch, NookBar starts with every zone shown and saves no layout until a complete scan.
  - Given NookBar is killed with kill -9 while a zone is hidden, When NookBar starts again, Then the log says the previous session ended abnormally and every zone is shown.
  - (neg) Given a normal quit, When NookBar starts again, Then the marker is absent and zones start as saved.
  - Draft: implemented (SessionMarker; kill -9 untested).
- **DATA-07** [MUST] Tests and scripts address the store through a folder they pass in, and never read or write NookBar's real data folder.
  - Given make test, When it ends, Then the real folder's listing and modes are as before.
  - (neg) Given a test that omits the folder argument, When it builds, Then it fails to compile (no default folder in the testable initializer).
  - Draft: implemented in part (defaults suites; store default was the real folder).
- **PERM-01** [MUST] NookBar asks for Accessibility or Screen Recording only when the user presses Allow… on the feature that needs it, with the reason shown first, and never at launch or by a probe that raises a prompt. Each press asks macOS while the permission is not allowed, then opens System Settings at its pane with the helper of PERM-11, so that macOS lists NookBar again after its row was removed (owner, 2026-11-16, ADR-FURL-2026-11-16-001).
  - Given a first launch with no grants, When NookBar runs for a minute, Then no permission request call was made.
  - (neg) Given the code, When the boundary test scans sources, Then AXIsProcessTrustedWithOptions with the prompt option and CGRequestScreenCaptureAccess appear in one adapter file of the shipped code only; S0's Debug-only probes, which ask only through the owner's `make probe-grants`, stay apart.
  - Draft: implemented (SystemPermissions.request).
- **PERM-02** [MUST] NookBar reads permission status only with calls that never prompt: AXIsProcessTrusted, CGPreflightScreenCaptureAccess, CLLocationManager.authorizationStatus and CBManager.authorization. For Accessibility and Screen Recording it reports granted, notDetermined (never asked, never seen granted), denied (asked, not granted) or revoked (granted once, off now), from the check and what `settings.json` remembers (slice 2, ADR-FURL-2026-11-16-001); Location and Bluetooth, with their restricted state, join with slice 9, read through `CLLocationManager.authorizationStatus` and `CBManager.authorization` only while a rule needs them or Settings is open.
  - Given Location is restricted by a profile, When Permissions opens, Then it shows Restricted, not Not allowed.
  - (neg) Given status is read 100 times, When counted, Then no prompt call ran.
  - Draft: implemented without restricted.
- **PERM-03** [MUST] WHEN an Accessibility call fails with kAXErrorAPIDisabled and NookBarScanner's own check then says it is not trusted, NookBar treats Accessibility as denied at once, whatever AXIsProcessTrusted last returned, and rechecks on app activation and after a request returns. An app that answers kAXErrorAPIDisabled while the scanner stays trusted refused it, which changes no permission (owner, 2026-11-08; finding 14). The rechecks arrive with slice 2; the kAXErrorAPIDisabled rule with slice 3, which makes the first Accessibility calls.
  - Given the user removes NookBar in System Settings while it runs, When the next AX call fails, Then the pane shows Not allowed and moving items stops.
  - (neg) Given a stale true from AXIsProcessTrusted, When an AX call returns apiDisabled, Then NookBar does not keep the stale true.
  - Draft: missing (draft refreshed on didBecomeActive only).
- **PERM-04** [MUST] NookBar works before any grant: hiding and showing by dividers, the status menu and Settings run without Accessibility or Screen Recording, and each feature that needs a permission says what it lacks. Each part arrives with its feature: the Permissions pane's purposes with slice 2, the dividers with slice 4, the arrangement's drags with slice 5, where an edit without Accessibility posts nothing and the arrangement says so with Allow….
  - Given no permission, When the user opens the hidden zone, Then the divider expands and the Settings Permissions pane lists what moving, clicking and pictures would add.
  - (neg) Given no Accessibility, When the user drags an item in the arrangement, Then no synthetic event is posted and the pane offers Allow….
  - Draft: implemented (draft spec section 7: hiding runs with no permission).
- **PERM-05** [MUST] NookBar asks for Location only when a Wi-Fi rule exists or is being saved, and for Bluetooth only when a Bluetooth rule exists, and shows both as Not needed otherwise. It arrives with slice 9's Wi-Fi and Bluetooth rules: a rule needs the permission while it exists, enabled or not, or while the editor shows it, and Allow… shows only then.
  - Given no Wi-Fi rule, When Permissions opens, Then Location reads Not needed and no prompt appears.
  - (neg) Given a Wi-Fi rule is saved without Location, When the rule is shown, Then it says the network name is unavailable and the rule does not fire on a nil name.
  - Draft: implemented (needs Location) with no gate before use.
- **PERM-06** [MUST] NookBar creates no CGEventTap and no IOHID manager, registers shortcuts with Carbon RegisterEventHotKey and watches the pointer with NSEvent global monitors for mouse events only, so Input Monitoring is not needed.
  - Given the code, When the boundary test scans it, Then CGEventTapCreate and IOHIDManager appear nowhere in the shipped code; S0's Debug-only probes, which measured G8 and G9 with an event tap, stay apart.
  - (neg) Given a build that adds a key-event global monitor, When the test runs, Then it fails (NSEvent.h:545 says key events are monitored only when trusted for Accessibility).
  - Draft: implemented in practice (draft spec named GlobalEventTapMonitor; the code uses NSEvent monitors).
- **PERM-07** [MUST] NookBar needs Automation only for the app an AppleScript rule names (RULE-14). It reads macOS's answer for that app only with a call that never prompts, asks through `SystemPermissions` only when the user presses Allow… on the rule, opens System Settings at Automation once macOS answered denied, and keeps no record of it in `settings.json`, since macOS tells not asked from denied. The app is signed with the Apple Events entitlement and its Info.plist holds NSAppleEventsUsageDescription; NookBarScanner holds neither.
  - Given no AppleScript rule, When the app runs, Then no Automation call is made and no prompt appears.
  - Given an AppleScript rule whose app was not asked yet, When the user presses Allow… while that app runs, Then macOS asks once, for that app.
  - (neg) Given Automation is read 100 times, When the calls are counted, Then none asks the user.
  - (neg) Given NookBarScanner's Info.plist and build settings, When checked, Then neither holds an Apple Events key.
  - Draft: missing (draft spec section 3 claimed the entitlement; the entitlements file holds only sandbox off and location: contradiction D9).
  - Slice 2 checked that no Apple Events key existed; SPEC-FURL-2026-11-10-006 adds both with RULE-14 (ADR-FURL-2026-11-10-004), and `make sign-check CONFIG=Release` checks them.
- **PERM-08** [MUST] The Permissions pane lists Accessibility, Screen Recording, Location and Bluetooth, each with state, purpose, Allow… and Open System Settings, refreshes when NookBar becomes active, and also shows when a permission was granted but is now turned off. Accessibility and Screen Recording arrive with slice 2, Location and Bluetooth with slice 9, which orders their states Allowed, Restricted, Not needed, Turned off, Not allowed; the welcome window keeps the first two.
  - Given Screen Recording was granted earlier and is now off, When Settings opens, Then a note says it is no longer allowed for this copy of NookBar, what NookBar cannot do without it, and to turn it off and on again when System Settings still shows it on, as after NookBar was signed again; Allow… is offered.
  - (neg) Given a granted permission, When the pane is drawn, Then no Allow… button shows.
  - Draft: implemented (PermissionsPane, PermissionsQuickSection; untested).
- **PERM-09** [SHOULD] NookBar opens System Settings at the pane of a permission through the x-apple.systempreferences privacy anchors and, when the anchor does not open the pane, opens the Privacy & Security page and shows the path as text. NookBar cannot tell whether System Settings understood the anchor, so it shows the path after every press, with the pane's name on the running macOS: on macOS 27.2 `Privacy_Accessibility` opens a pane named Device Control and Data Access (slice 2, T11).
  - Given Open System Settings is pressed for Screen Recording, When System Settings opens, Then it shows Privacy & Security, ideally the Screen & System Audio Recording pane.
  - (neg) Given an anchor that no longer exists, When pressed, Then the text path 'System Settings > Privacy & Security > ...' is shown, not nothing.
  - Draft: implemented (anchors Privacy_Accessibility, Privacy_ScreenCapture, Privacy_LocationServices, Privacy_Bluetooth).
- **PERM-10** [SHOULD] WHEN hiding or moving is on and Accessibility is missing, the status item's menu shows Allow Accessibility…, which opens Settings at the Permissions pane. Slice 5 builds it: hiding is always on, and the menu is made each time it opens.
  - Given Accessibility is missing, When the user opens the status menu, Then the first item is Allow Accessibility….
  - (neg) Given Accessibility is granted, When the menu opens, Then the item is absent.
  - Draft: missing.
- **PERM-11** [MUST] WHEN NookBar opens System Settings for Accessibility or Screen Recording while its own check does not grant it, from Allow… or Open System Settings, it shows a helper beside System Settings' window: the permission's name as its row says it, the running copy's icon to drag into the list, what to do, and, when NookBar is listed but still not allowed, to turn it off and on again or to remove it with − and drag it in again. The helper shows only while System Settings is the frontmost app, 12 pt right of its window with the tops level or left of it when there is no room, 8 pt inside the display, and follows it within 1 s; it reads System Settings only from the running apps and the window list's owners, levels and bounds, so it needs no Screen Recording. It closes once NookBar's own check grants the permission, on its close button, when another permission's helper replaces it, when System Settings quits or has not started 5 s after the request, or after 10 minutes behind other apps, and logs why. It never shows when only NookBarScanner is not trusted (SPEC-FURL-2026-11-16-001, R3 to R5 and R7, ADR-FURL-2026-11-16-001). WHEN the user presses Open System Settings for either permission while its row reads Allowed, the helper shows in its read-as-allowed form, since macOS does not tell a running NookBar that its row was removed with − (finding 34): it keeps the title, the name, the icon and the line to drag NookBar in and turn it on, says that a row removed while NookBar runs still reads Allowed, to drag NookBar in again or to restart it, and offers Restart NookBar. That form does not close because NookBar's own check allows the permission, stays when NookBarScanner says it is not trusted, turns into the usual helper once NookBar's own check reads the permission not allowed, and the log adds `read as allowed` when it shows. By the owner's choice of 2026-11-18, which keeps this in PERM-11 rather than in a superseding record, it narrows three points of ADR-FURL-2026-11-16-001's decision for this form only: the helper closing once NookBar's own check allows its permission, the helper never showing when only NookBarScanner is not trusted (this form stays when NookBarScanner says so while it shows, though it never opens in that state), and Restart NookBar only for Screen Recording that is not allowed (SPEC-FURL-2026-11-18-007, R1, R2, R4).
  - Given Accessibility is not allowed, When the user presses Allow…, Then System Settings opens at its pane and the helper shows beside it with NookBar's icon, and a drag of the icon carries the running copy's bundle.
  - (neg) Given the helper shows, When another app comes in front of System Settings, Then the helper hides without closing, and shows again when System Settings comes back.
  - Draft: missing.
- **PERM-12** [SHOULD] WHERE Screen Recording is not allowed and NookBar opened its pane during this run, every Screen Recording row and its helper offer Restart NookBar, which restarts NookBar with the launch arguments a Debug build passes on, since macOS applies Screen Recording only to a NookBar that starts after the grant (SPEC-FURL-2026-11-16-001, R6). The helper's read-as-allowed form of PERM-11 offers Restart NookBar for Accessibility and Screen Recording alike, and the log says `Restarting for accessibility` or `Restarting for screen-recording`; the rows' Restart NookBar keeps the condition above (SPEC-FURL-2026-11-18-007, R3).
  - Given the user pressed Allow… for Screen Recording, When the row shows, Then it offers Restart NookBar.
  - (neg) Given Screen Recording is allowed, or its pane was not opened in this run, When the row shows, Then it offers no Restart NookBar; Accessibility's row never does.
  - Draft: missing.
- **SETT-01** [MUST] Settings is one resizable window with a sidebar, and each section appears only when its feature exists; the full set is General, Menu Bar, Secondary Bar, Rules, Profiles, Appearance, Shortcuts, Widgets, Advanced, Permissions and About. Slice 6 adds Secondary Bar and Widgets, slice 9 Rules, after Secondary Bar.
  - Given the permissions slice is built, When Settings opens, Then the sidebar lists General, Permissions and About and no empty panes.
  - (neg) Given a section's feature is not built, When Settings opens, Then the section is not listed.
  - Draft: implemented (11 sections in NavigationSplitView, partly read).
- **SETT-02** [MUST] Settings opens at a requested section from the status menu, Command-comma, a second copy's reopen request, onboarding, a rule's link and nookbar://settings?section=, and remembers the window frame and last section. Each entrance arrives with its slice: the first three with slice 1, onboarding with slice 2, a rule's link with slice 9 (Open Permissions on a rule that needs a permission), the link with slice 12.
  - Given About was shown last, When Settings… is chosen in the status menu, Then Settings shows About at the frame it had.
  - (neg) Given an unknown section name, When opened, Then Settings opens at General and logs nothing personal.
  - Draft: implemented (SettingsNavigation, present(section:)).
- **SETT-03** [MUST] A setting takes effect and is saved when changed, with no Apply button, except system spacing (Apply Spacing) and the interface language (restart).
  - Given the auto-hide delay slider moves to 10 s, When 300 ms pass, Then settings.json holds 10 and the timer uses 10.
  - (neg) Given a hand-edited settings.json whose Settings section is `bogus`, When NookBar starts, Then Settings opens at General and the file is rewritten with `general` (the auto-hide delay's clamp is HIDE-04's).
  - Draft: implemented.
- **SETT-04** [MUST] Reset All Settings restores the settings file to defaults after a confirmation, leaves system spacing alone (BAR-09, section 8), and keeps the language, profiles, rules, spacers, groups and widgets, and the welcome's progress and what NookBar remembers of permissions, which are not settings (slice 2).
  - Given changed settings and two profiles, When the user confirms reset, Then settings are default and both profiles remain.
  - (neg) Given the user cancels the confirmation, When it closes, Then nothing changes.
  - Draft: implemented (resetAllSettings).
- **SETT-05** [MUST] Every new Settings string is English in code with a reviewed Vietnamese translation in the same change, and each section is drawn in both languages by make snapshots.
  - Given a new pane, When make strings-check runs, Then every key has a reviewed Vietnamese value.
  - (neg) Given a key without a translation, When StringCatalogTests runs, Then it fails.
  - Draft: partial (draft Texts.swift and verbatim strings: several panes had untranslated verbatim text).
- **LOGIN-01** [MUST] NookBar offers Open at login in Settings > General through SMAppService.mainApp, shows the current status each time Settings appears, and WHEN the status is requiresApproval shows that it needs approval in System Settings with a button calling SMAppService.openSystemSettingsLoginItems.
  - Given the toggle is turned on, When register succeeds with status enabled, Then it shows on.
  - (neg) Given status requiresApproval, When Settings appears, Then it shows off with 'Needs approval in System Settings' and the button, not on.
  - Given register throws, When the toggle is used, Then the toggle returns to its real state and a localized error shows without a path.
  - Draft: implemented (SystemLoginItem; treats only .enabled as on; no approval hint; untested).
- **LOGIN-02** [MUST] NookBar never enables Open at login without the user's action.
  - Given a first launch, When onboarding is skipped, Then SMAppService status is notRegistered.
  - (neg) Given onboarding step 3, When the user presses Skip, Then register is not called.
  - Draft: implemented (off by default).
- **ONB-01** [MUST] WHEN NookBar runs for the first time, it shows one onboarding window of at most 4 steps: what NookBar is and where its icon is, permissions (Accessibility for moving and clicking items, Screen Recording as optional for pictures and names) with Allow… and Not Now, Open at login (off), and where Settings are. It shows at each launch, at the step it showed last, until the user presses Done, Skip or Open Settings or closes it, so that a quit midway, such as macOS's Quit & Reopen after Screen Recording is turned on, brings it back (owner, 2026-11-07).
  - Given no onboarding flag, When NookBar starts, Then the window opens once, in the system language.
  - (neg) Given the user presses Not Now on permissions, When onboarding ends, Then NookBar runs in the no-permission mode of PERM-04 and does not ask again at launch.
  - Draft: missing (B10, never built).
- **ONB-02** [MUST] Onboarding never raises a system prompt before the user presses a button, never shows in a copy that handed over to another, and is skippable at every step.
  - Given a second copy opened during onboarding, When it hands over, Then the earlier copy shows its Settings and onboarding stays as it was.
  - (neg) Given the window is closed with Command-W, When NookBar continues, Then no permission request was made.
  - Draft: new.
- **ONB-03** [SHOULD] Settings > About offers Show Welcome to reopen onboarding, and a later feature that needs a permission asks inline at that feature, not by repeating onboarding.
  - Given onboarding done, When the user presses Show Welcome, Then it opens again.
  - (neg) Given an update adds Wi-Fi rules, When it first runs, Then onboarding does not reopen.
  - Draft: new.
- **ONB-04** [MAY] A launch argument of Debug and measure builds, `-NookBarOnboarding show` or `skip`, shows or skips onboarding for that launch so smoke and measure runs are repeatable; `make snapshots` draws each step in its own mode.
  - Given make snapshots, When it runs, Then each step is drawn in en and vi; Given -NookBarOnboarding skip, When make measure runs, Then no window opens.
  - (neg) Given a Release build, When the argument is passed, Then it is ignored.
  - Draft: new.
- **DIAG-01** [MUST] WHEN the user presses Copy Diagnostics, NookBar copies one plain-text summary with the version and build, macOS version, architecture, language, permission states, scanner state and last scan duration, item counts per zone, display count and notch presence, and the booleans and enums of the settings, and no names. Each line arrives with the slice that has its fact: slice 1 gives the versions, architecture, language, the scanner's answer and its time, displays and notch, the last start and the set-aside files; slice 2 the permission states, the Open at login status and the welcome's progress; slice 3 the menu bar's last reading in counts, HIDE-19's decision on it and NookBarScanner's trust; slice 10 the displays NookBar remembers and the notch switch, with the notch as HIDE-08's geometry finds it.
  - Given a rule named 'Work VPN', an item titled 'Slack' and the SSID 'Home', When diagnostics are copied, Then the text contains none of those strings.
  - (neg) Given the summary text, When searched for the user's account name, the host name or any bundle ID of another app, Then there is no match.
  - Draft: implemented (summary line with counts and accessibility; 'Debug Diagnostics' and 'Copy Diagnostics' are one action).
- **DIAG-02** [SHOULD] Settings > About offers Open Data Folder, which opens the folder in Finder and creates it if missing, and a Reveal of the newest unreadable file when one exists.
  - Given no folder, When pressed, Then it is created with mode 0700 and opened.
  - (neg) Given an unreadable file exists, When About opens, Then the reveal button is shown; otherwise absent.
  - Draft: implemented (Open in Finder).
- **DIAG-03** [MUST] NookBar's logs never carry personal or third-party text in public: strings that come from other apps, rules, networks, devices, commands, URLs or paths are logged private or not at all, and only counts, durations, enum cases, versions and error domain with code are public.
  - Given an item titled 'Slack' is read, When make logs-recent is shown, Then the title is not visible or shows as private.
  - (neg) Given a log line with privacy: .public on a variable string, When the source scan runs, Then the test fails unless the expression is on its allow-list.
  - Draft: partial (draft marked file names public; security.md allows item names in logs; some draft messages include item titles and rule names).
- **DIAG-04** [SHOULD] make smoke checks the redaction rule: a Debug-only canary string logged private must not appear in log show, while a public marker does.
  - Given the canary, When smoke reads the log, Then the marker is found and the canary is not.
  - (neg) Given a canary logged public by mistake, When smoke runs, Then smoke fails.
  - Draft: new.
- **DIAG-05** [MUST] NookBar makes no network connection of its own: no analytics, no crash upload, no update check.
  - Given `make measure`'s 60 s idle run, When the process's sockets are listed, Then it has no network socket.
  - (neg) Given a code change that imports a networking or analytics API, When the boundary test runs, Then it fails.
  - Draft: implemented (Sparkle and iCloud sync deferred by the owner, draft spec section 7).
- **DIAG-06** [MAY] NookBar can export its own log entries of the last hour to a file the user picks, through OSLogStore for the current process, with the same redaction.
  - Given Export Logs and a chosen file, When saved, Then the file holds only NookBar's subsystem entries.
  - (neg) Given the user cancels the panel, When it closes, Then no file is written.
  - Draft: missing.
- **PERF-01** [MUST] At idle after 60 s, with no window open, NookBar's memory footprint (as footprint reports it) stays at or under the budget set from a measured baseline plus 10 percent, rounded up to a whole MB (`scripts/measure-budgets.txt`). A slice that moves the baseline says why: slice 4's divider pairs add four status items of about 1 MB each, so its baseline is 21.0 MB and its budget 24 MB (the owner confirmed it on 2026-11-08).
  - Given the Release build idles 60 s, When make measure runs, Then footprint is recorded and compared with the stored budget.
  - (neg) Given a slice raises idle footprint by more than 10 percent over its budget, When make measure runs, Then it reports over budget.
  - Draft: unmeasured (spec: 38.5 MB, marked passed with no measurement).
- **PERF-02** [MUST] At idle for 60 s NookBar uses at most 0.3 percent average CPU and at most 1 idle wakeup per second, with timers only for features that need them. The owner raised the CPU budget from 0.1 percent on 2026-11-07: at idle AppKit handles the menu bar updates that the window server and FrontBoard send to the status item, which cost 0.13 to 0.18 percent on this Mac with no NookBar code on the stack (slice 1); a slice that finds a way to cut that cost lowers the budget again.
  - Given no rule, no style and no pointer reveal on, When measured over 60 s, Then CPU is at most 0.3 percent.
  - (neg) Given a rule with a 60 s script check, When measured, Then the wakeups are attributed to that rule and the budget is raised only for that case.
  - Draft: unmeasured (spec: 0.0 percent; RULE-01 admits timers for script, icon and time-window checks: D6).
- **PERF-03** [MUST] A registered hotkey brings up its target in at most 40 ms at the 95th percentile, from the key event's system timestamp to the first window ordered front.
  - Given 50 benchmark presses of the Quick Search hotkey, When measured, Then p95 is at most 40 ms.
  - (neg) Given a handler that blocks the main actor 60 ms, When measured, Then the benchmark fails.
  - Draft: unmeasured (SEARCH-08 says under 40 ms, spec table says 42 ms).
- **PERF-04** [SHOULD] NookBar adds its status item within 500 ms of process start on a warm launch (median of 10 launches).
  - Given 10 launches with make measure, When the log line 'Added the status item' is compared with the process start time, Then the median is at most 500 ms.
  - (neg) Given the single-copy check or the scanner call sits on the launch path, When measured, Then it fails; the scanner call stays asynchronous.
  - Draft: unmeasured (spec: cold start at most 320 ms).
- **PERF-05** [SHOULD] While the secondary bar slides in, no display-link gap exceeds twice the display's frame interval, and the refresh rate is logged with the result.
  - Given a 120 Hz display, When the bar slides, Then the largest gap is at most 16.7 ms and the log shows the rate.
  - (neg) Given a 60 Hz display, When it slides, Then the same rule uses 33 ms and the budget does not claim 120 FPS.
  - Draft: unmeasured (spec: 60 FPS, 120 on ProMotion; STYLE-07).
- **PERF-06** [MUST] Every status item NookBar reads is either named by a stable identity (HIDE-18: an app's only item by its identifier or bundle, several by identifier, description or title), a system item of MenuBarAgent, or flagged unnamed, and layout saving stays off while any item is unnamed; the share of stably named items on this Mac is reported, in each scan's log line and in Copy Diagnostics (slice 3: `7 of 7 named` on this Mac).
  - Given 25 items of which 24 have a stable name, When a scan's log line is read, Then it reports 24 of 25 by count and no names, and layout saving is off.
  - (neg) Given all items named, When saving, Then layout saving is allowed.
  - Draft: unmeasured (spec: 98.5 percent on a 50-app set; the test does not exist: D7).
- **PERF-07** [MUST] After kill -9 with zones hidden, the next launch starts with every zone shown and every third-party item is on screen within 3 s of that launch.
  - Given zones hidden and kill -9, When NookBar starts, Then the log says it started with every zone shown and the owner sees every item.
  - (neg) Given a normal quit with zones hidden, When NookBar starts, Then zones come back as saved.
  - Draft: unmeasured (kill -9 untested: D8).
- **PERF-08** [MUST] Every path that opens a zone temporarily restores it when it ends, whether it succeeds, throws or is cancelled.
  - Given a capture that throws, When the test fakes the failure, Then the zone returns to hidden.
  - (neg) Given a cancelled task during a reveal lease, When it ends, Then the zone is not left open.
  - Draft: obsolete as drafted (defer guard in the screen scraper; ScreenCaptureKit captures windows off screen, draft spec section 7).
- **PERF-09** [MUST] A local command, make measure, runs the Release build, takes footprint, CPU, wakeups, launch time and signpost summaries into build/measure/ as text and compares them with the stored budgets, and CI does not run it.
  - Given make measure, When it ends, Then build/measure/summary.txt lists each budget with its value and pass or fail.
  - (neg) Given NookBar already runs, When make measure starts, Then it refuses like make smoke does.
  - Draft: missing.

### Zones and hiding (HIDE)

Three zones, read right to left from NookBar's icon: Visible, Hidden and Always hidden. A divider status item hides the items on its left by growing (HIDE-31 caps it); NookBar moves other apps' items with tagged ⌘-drags, which need Accessibility; every launch, quit, SIGTERM and crash ends with every item shown.

- **HIDE-01** [MUST] NookBar keeps every movable status item of other apps in one of three zones (Visible, Hidden, Always hidden), read right to left from NookBar's icon, and WHEN the user changes the arrangement in Settings, NookBar moves items with the fewest Command-drags, as HIDE-32 plans them, until the menu bar matches. Since 2026-11-09 (SPEC-FURL-2026-11-09-009) the user drags items between the zones' wells in Settings › Menu Bar (upgraded in `SPEC-FURL-2026-11-17-002` to AppKit `NSDraggingSource` overlays with cached icons, `>= 2.5 pt` threshold inside horizontal `ScrollView`, and bottom-anchored progress notices so wells stay put), or moves them from a chip's menu, and each drop becomes the same edits. Slice 5 (SPEC-FURL-2026-11-08-003) updated in `SPEC-FURL-2026-11-17-002`, `SPEC-FURL-2026-11-17-005`, and `SPEC-FURL-2026-11-17-007` (`ADR-FURL-2026-11-21-003`): Settings › Menu Bar's arrangement lists the last full reading's items by zone (a full reading is taken with every zone shown, complete, with no item known only by its place, NookBar's items in order and the main display's menu bar on screen); `900 ms` after the last edit NookBar smoothly opens every zone (`LengthAnimation`), takes a full reading, applies the changes to it in order, drags with tagged ⌘-drags starting dwell-stabilized snappy (`pace: .snappy`, `470 ms` with `180 ms` hold, `16 × 10 ms` sweep, `80 ms` target dwell, and `25 ms` post-release settle on `pass 1`, clearing rightward non-zone anchors by `25%` into the next item and capping `pass 1` landing waits at `900 ms`) and escalating to held (`pace: .held`, `960 ms` on `pass 2` or repeated `ControlRepair` steps), holds the zones open for `450 ms` (`arrangeCloseDelay`) so follow-up drops avoid re-opening, glides back when done, and saves the last reading when it matches; otherwise it reports the arrangement not reached and saves nothing. WHEN Settings › Menu Bar first shows in an opening of the Settings window without a full reading, NookBar takes one itself, every zone shown under a lease for about a second, and the zones go back as the user chose them (SPEC-FURL-2026-11-19-001).
  - Given Accessibility is granted, item A is Visible and Hidden is empty, When the user drops A in Hidden, Then the planner returns exactly one move for A, dropped right of the always-hidden divider, and the next scan matches within two passes
  - Given the target order equals the current order, When the user applies it, Then zero events are posted
  - (neg) Given Accessibility is not granted, When the user edits the arrangement, Then no event is posted, the saved arrangement is unchanged and a notice names Accessibility
  - Draft: implemented in draft (Settings drag UI unread). Check: unit (`LayoutControllerTests`, `ItemDragTests`, `ArrangementPlannerTests`), owner (slice 5's T10). Gate: G1, G2.
- **HIDE-02** [MUST] WHEN the user clicks NookBar's icon, NookBar toggles the Hidden zone; WHEN the user Option-clicks it, NookBar toggles the Always hidden zone; WHEN the user right-clicks or Control-clicks it, NookBar opens its menu. None of it needs a permission. Settings › Menu Bar's Show Hidden Items and Hide Items do what a click does, so that the zones are reachable while macOS hides the icon for lack of room (slice 4).
  - Given every zone collapsed and no permission granted (fakes), When the icon gets a left mouse-up without modifiers, Then Hidden shows: its divider takes its shown length and its extension goes back to 0 pt, and Always hidden stays collapsed
  - Given Hidden shown, When Option-click, Then Always hidden shows too; Given every zone collapsed, When Option-click, Then both show, since Always hidden sits behind Hidden; When a plain click follows, Then both collapse
  - (neg) Given any state, When a right mouse-up or a left mouse-up with Control arrives, Then no length or visibility changes and the menu opens with Settings… and Quit NookBar
  - Draft: implemented. Check: unit (`IconClickTests`, `ZonesControllerTests`, `StatusItemControllerTests`; slice 4 replaced the examples only the owner could run). Gate: G1. On macOS 27.2 an Option-click reached NookBar as a plain click (owner check, 2026-11-09), so Option and Control also count from the keys held as NookBar handles the click (SPEC-FURL-2026-11-13-001); the owner's Option-click on the real bar confirms it.
- **HIDE-03** [SHOULD] WHEN the pointer rests for the hover delay (default 300 ms) in the empty stretch of a menu bar, or is clicked there, or the scroll wheel moves up (or swipes horizontally left `deltaX <= -2` with `abs(deltaX) > abs(deltaY)`) there, NookBar shows the Hidden zone; WHEN it scrolls down (or swipes horizontally right `deltaX >= 2` with `abs(deltaX) > abs(deltaY)`) there or clicks empty stretch left of drawn controls while Hidden shows (and Always hidden is hidden or holds nothing; compact Always hidden that still shows items it does not count keeps such a click from hiding Hidden, R3.i of `SPEC-FURL-2026-11-21-001`), NookBar hides it. A ⌘-press, which starts a ⌘-drag that moves an item, is never such a click (SPEC-FURL-2026-11-19-001). `SPEC-FURL-2026-11-16-005` / `ADR-FURL-2026-11-21-003` + `SPEC-FURL-2026-11-18-001` / `ADR-FURL-2026-11-18-001` turns hover, click and scroll ON by default (preserving explicit `false` in saved files), supports two-finger horizontal trackpad swipes (`scrollingDeltaX`) alongside vertical `scrollingDeltaY`, spans all displays out to `menusEnd + 4` with primary/secondary fallbacks and secondary `rightReserved` >= 180 pt, keeps `ScrollGate` independent of hover/click dwell, and counts once per entry into a stretch while the secondary bar and Quick Search are closed.
  - Given hover is on and Hidden collapsed, When the pointer rests 300 ms on the hidden pair's extension, Then the Hidden zone shows, and not again until the pointer leaves the stretch and comes back
  - Given a scroll of deltaY 3 then another within 400 ms, When processed, Then only the first counts
  - (neg) Given the pointer is over another app's item, inside the app menus or below the bar, When 300 ms pass, Then nothing opens
  - (neg) Given hover, click and scroll are off, Then no mouse monitor is installed
  - (neg) Given an event carries NookBar's tag, When received, Then it is ignored
  - Draft: implemented, untested. Check: unit (`PointerRevealTests`, `PointerRevealControllerTests`), owner. Gate: G9.
- **HIDE-04** [MUST] WHEN a zone the user opened (a click, an Option-click or Show Hidden Items) is shown and Collapse automatically is on (the default), NookBar waits the auto-hide delay (default 5 s, 1 to 60) and then collapses every zone, unless a rule holds one (slice 9), if the pointer is off the menu bar and no menu is open (no on-screen window at the pop-up menu level, S0 G4); otherwise it asks again every 2 s. Zones shown at launch, after an unclean session or for safety never collapse this way (slice 4).
  - Given Hidden shown by a click at t0 and the pointer outside the bar, When 5 s pass, Then every zone collapses
  - Given a rule pinned Hidden, When the delay ends, Then it stays shown
  - (neg) Given the pointer is inside the bar at 5 s, When decided, Then the policy answers wait 2 s and nothing collapses
  - (neg) Given a menu is open, When decided, Then wait 2 s
  - (neg) Given a hand-edited settings.json with delay 999, When NookBar starts, Then the delay is 60 and the file is rewritten (SETT-03)
  - Draft: implemented. Check: unit (`AutoCollapseTests`, `AutoCollapserTests`, `ZonesControllerTests`, `NookBarSettingsTests`); smoke checks no menu is open at launch on this Mac. Gate: G1, G4.
- **HIDE-05** [SHOULD] WHERE Show Hidden items on a display with room is on (Settings › Menu Bar, `menuBar.showsHiddenWithRoom`, on by default), WHILE the display NookBar's windows are on has room for every Visible and Hidden item, NookBar holds Hidden shown; on a display without that room the zones go back to the user's choice. Exception: with the setting off, auto-collapse alone keeps Hidden shown, on a main display wider than 2560 pt where Visible and Hidden fit, as slice 6 (Q8) did. `SPEC-FURL-2026-11-20-003` / `ADR-FURL-2026-11-21-003`: NookBar judges the display in use at the launch's restore, when a check reads its items in order, or does not judge them on a narrower display's bar (`SPEC-FURL-2026-11-21-009`), on another display than last time, 1 s after a display change, on each full reading and at auto-collapse. It has room when Hidden's leftmost item, or Visible's when Hidden is empty, placed at the same distance from that display's right edge as a full reading found it, starts 8 pt right of both the front app's menus and the notch; with no reading or no menus' end, a display without a notch has room and one with a notch has none. A change of the display in use takes that display's answer at once, before a recovery or a waiting collapse of the same check. Hidden is held, not chosen: the hold never shows Always hidden and never changes `zonesAtQuit` or a display's record. A click or a Settings command that collapses Hidden ends the hold, and the checks, until the display in use changes or NookBar launches again; one that only opens zones, or collapses Always hidden alone, keeps it. The log says `Room: display <n> of <m> has room for Visible and Hidden (<basis>)`, or `has no room`, the basis `reading`, `no notch, no reading` or `notch, no reading`.
  - Given the 2560 pt LG in use, the 1512 pt built-in display beside it and no full reading, When NookBar restores the zones as saved collapsed, Then Hidden shows with Always hidden collapsed, and `zonesAtQuit` stays collapsed
  - Given Hidden held on the LG, When NookBar's windows are read on the built-in display, Then Hidden collapses with cause `room` to the 1080/1080 pt pair, and the windows back on the LG show it again
  - Given a full reading whose leftmost Hidden item lies 860 pt from the LG's right edge, When the built-in display is in use, Then it has no room (4072 − 860 = 3212 < 3408.5 + 8)
  - (neg) Given Hidden held on the LG, When the user clicks the icon, Then Hidden collapses and stays so on the LG, auto-collapse included, until the windows go to another display
  - (neg) Given the setting off, When the windows go to the LG, Then nothing changes, and auto-collapse keeps Hidden only on a main display wider than 2560 pt
  - Draft: implemented. Check: unit (`ZonesRoomHoldTests`, `RoomCheckTests`, `SecondaryBarControllerTests`), smoke. Gate: G1.
- **HIDE-06** [SHOULD] WHEN any trigger would show the Hidden zone (click, hover, scroll, shortcut, rule) and the Visible plus Hidden items do not fit between the app menus (or the notch) and the screen edge, NookBar opens the Secondary bar instead of expanding the bar. Slice 6: on a click on the icon or the Show or Hide widget (Settings' Show Hidden Items always opens the zone), with Accessibility, NookBar asks NookBarScanner for the right edge of the front app's menus (`NSWorkspace.menuBarOwningApplication`, 300 ms) and compares it, and the notch's right edge, plus 8 pt with the leftmost item of the zones the click would show, as the last reading with every zone shown placed it; without Accessibility, such a reading or an answer, it opens the zone as before. `SPEC-FURL-2026-11-17-006` / `ADR-FURL-2026-11-17-006`: adds opt-in `Always open Secondary Bar` (`alwaysShow`, default `false`) which opens Secondary Bar directly for icon clicks, Show/Hide widgets, and `PointerReveal` show triggers when collapsed; projects both leftmost item frame (`NotchCheck.span`) and `menusEnd` onto the clicked target display before testing its notch; and dismisses hover-opened bars `350 ms` after the pointer exits both menu bar and `SecondaryBarPanel`.
  - Given room 700 pt and items needing 820 pt, When the shortcut fires, Then the Secondary bar opens and no divider changes
  - Given the same state, When a rule reveals an item, Then it takes the same route
  - (neg) Given items fit, When the icon is clicked, Then the in-bar zone opens
  - Draft: partial (only the click path chooses the bar). Implemented for icon, Show/Hide widget, and pointer reveal gestures (including multi-display projection, `alwaysShow`, and `350 ms` hover exit dismissal). Check: unit. Gate: G1.
- **HIDE-07** [MUST] WHEN a new status item appears, NookBar places it in the zone the user chose for new items (default Hidden) and records it. Slice 5: macOS puts a new item at the far left, inside a collapsed Always hidden zone, where Accessibility does not list it (finding 23), so NookBar finds it in the next full reading (HIDE-01): at launch, when the user shows every zone, or while it arranges. It tries each item once a session; without Accessibility it records the item where it sits and in the profile's unplaced list, and the first full reading once it may drag places it.
  - Given newItemZone is Hidden and a new item appears at the far left, When the next full reading comes with Accessibility, Then one move puts it right of the always-hidden divider
  - Given newItemZone is Visible, Then it goes right of NookBar's icon
  - (neg) Given Accessibility is not granted, When a new item appears, Then no move is attempted and the item is recorded as unplaced
  - (neg) Given a move was already attempted for that item this session, Then it is not retried
  - Draft: implemented. Check: unit (`LayoutControllerTests`, `ArrangementRecordingTests`). Gate: G1, G2.
- **HIDE-08** [SHOULD] WHERE the setting is on and a display has a notch, NookBar moves into Hidden the Visible items that leave its icon no room right of the notch (the gap between the display's auxiliary top areas). `SPEC-FURL-2026-11-20-003` / `ADR-FURL-2026-11-21-003`: macOS 27 lays the items that do not fit right of the notch out on its left, never under it, so NookBar measures the icon and every item right of it on the reading's menu bar, their widths with the gaps the reading shows (a gap across that bar's own notch counts as its median gap) and the room left at the right edge, against the room right of each notch less 48 pt (`NotchCheck.clearance`: MenuBarAgent's » with its gap and macOS's margin beside the notch); items with a stable key that are not locked go from the one next to the icon until the rest fits. A run that does not reach its target, as when NookBar's windows go to another display while it drags, is tried again at a later reading, at most three runs an item a session (`SPEC-FURL-2026-11-20-003` R10). Slice 10 (SPEC-FURL-2026-11-10-001): the setting is Keep items right of the notch (Move items out from under the notch until 2026-11-20) in Settings › Menu Bar, off by default; Visible means right of NookBar's icon in a reading, and a reading without the icon checks nothing; a frame read on another display's menu bar is projected onto the notch's display at the same distance from the right edge, since macOS lays status items out from the right edge of every menu bar; until 2026-11-20 an item moved only when its frame covered the notch's inside, not merely touching its edge. The items go first into Hidden in one run of the arrangement's queue (tagged ⌘-drags from `EventDragger` only, ADR-FURL-2026-11-08-003), are saved in Hidden in the profile in use, and each is moved once a session (a run that does not reach its target is tried again, at most three runs, `SPEC-FURL-2026-11-20-003` R10); NookBar's own items, system items, locked items and items known only by position never move. Nothing moves in a copy that records its drags, without Accessibility or leave to post, with the profile in use locked, a mode on or the layout unsettled, and the log says why once a session. The one exception is the retry of a notch run that dragged and then had no reading NookBar trusts, because the main menu bar stayed hidden or Mission Control stayed open past the run's wait. While the flag it set is the only hold and the profile in use is the same, the next reading with the bar on screen and the icon runs it again, and the flag clears once the retry leaves the bar matching the saved layout. A retry that does not finish, other than by Stop or quitting, is tried again at a later reading. Such a run, like one refused before the zones show, counts as one of its items' three runs (`SPEC-FURL-2026-11-21-006` R2, `ADR-FURL-2026-11-21-002`).
  - Given the built-in display measured on this Mac (x 2560 to 4072, safeAreaInsets.top 32, auxiliary top areas 663.5 pt wide each, so the notch spans x 3223.5 to 3408.5), When a reading on the LG has NookBar's icon at x 1869 and the icon and the items right of it take 691 pt, three of them 22, 22 and 70 pt wide next to the icon with 14 pt gaps, Then those three move to Hidden (691, 655, 619, 535 pt against 615.5)
  - Given a reading on the built-in display with the icon and two items left of the notch, When the icon and the items right of it take 702 pt, Then the two items and the first one right of the notch move
  - Given a run that ended `controls-missing` because NookBar's windows went to the built-in display while it dragged, When a later reading still finds those items not fitting, Then a new run moves them
  - (neg) Given three runs for the same item that did not reach their target, When a later reading comes, Then that item is not tried again this session
  - Given Always hidden items under the notch, Then they are left alone
  - (neg) Given the icon and the items right of it taking 600 pt, Then nothing moves
  - (neg) Given a display with zero safeAreaInsets and empty auxiliary areas, Then nothing is moved
  - (neg) Given a fixed item (Clock) at the edge, Then it is never moved
  - (neg) Given an item tried this session, When a later reading shows it still in the way, Then it is not tried again
  - Draft: partial (opt-in; the fit test of `SPEC-FURL-2026-11-20-003`; moves untested on hardware). Check: unit (`NotchCheckTests`, `NotchRunTests`), smoke (step 19), owner (T11 of slice 10, with the real notch and real drags). Gate: G2.
- **HIDE-09** [SHOULD] NookBar keeps zone settings and open or closed state per display (keyed by the display's UUID), applies the physical zone state of the display that triggered it, and shows the Secondary bar independently per display. Slice 10 (SPEC-FURL-2026-11-10-001): `settings.json` keeps at most 16 records, the most recently used first, each with a display's UUID (`CGDisplayCreateUUIDFromDisplayID`), the zones the user left while it triggered their change, and its auto-collapse choice (Same as all displays, Collapse automatically, Keep shown), set in Settings › Menu Bar › Displays while more than one display is plugged in; a display without a record follows the shared settings and `zonesAtQuit`. The triggering display is the one whose menu bar the pointer is on at a click on the icon, a widget or a group's button, the one under the pointer for a shortcut or the pointer's gestures, and the one that shows NookBar's icon for Show Hidden Items, Hide Items, the launch and a display change. The user's changes, auto-collapse and the restore become that display's record; auto-collapse after an opening follows that display's choice; a clean launch restores the record of the display that shows the icon; and 1 s after a display change that brings the icon to a display with a record, its zones apply, only once the launch's restore ran, after a clean start and with no problem flagged. There is one physical in-bar state: the zones shown from display 2 show on display 1 too, and the collapsed pair follows the connected displays: with two or more, the widest display's even pair on every display (HIDE-31, `ADR-FURL-2026-11-21-003`). Each display has a secondary bar of its own: closing one leaves the others, a click inside one closes no other, and a click outside every bar, Escape, a Space or display change, another app and Quick Search close them all.
  - Given display A set to Keep shown and display B following the shared auto-collapse after 5 s, When Hidden opens from a click on A's icon, Then it stays shown; When it opens from B, Then every zone collapses after 5 s
  - Given A's record shows Hidden and B's is collapsed, When a display change brings NookBar's icon to B, Then 1 s later every zone collapses with cause `display`, and when the icon comes back to A, Hidden shows again
  - (neg) Given an unclean start, or a display change before the launch's restore, When the icon comes to a display whose record is collapsed, Then every zone stays shown
  - Given bars open on displays 1 and 2, When display 1's bar is closed by a click on its icon, Then display 2's stays open with its members
  - Given display 2 is unplugged and replugged, When it returns, Then its record comes back by UUID
  - (neg) Given Hidden opened from display 2, When the lengths are read, Then NookBar's five items have one set of lengths for every display: the widest display's pair (HIDE-31)
  - Draft: partial (one shared ZoneState; spec 7 records this as a deviation). Check: unit (`DisplayRecordsTests`, `DisplayZonesTests`, `SecondaryBarControllerTests`, `ShortcutAnchorTests`), snapshot (`settings-menu-bar-displays`), smoke (step 11), owner (T12 of slice 10, with a second display).
- **HIDE-10** [SHOULD] WHERE Show divider lines is on (the default) and a zone is shown, NookBar draws a faint line on that zone's divider: solid for Hidden, dashed for Always hidden only once a reading taken with every zone shown found an item there that Always hidden counts (HIDE-31), so not without Accessibility (slice 4). When a zone opens, the line comes once the check after the change has run on a still bar, even if it finds a problem, not at the spring's last step, while macOS may still be sliding the divider's window into place (finding 31). WHERE Settings › Menu Bar › Customize's Gap beside the divider is Arrow, a shown zone's extension draws a ‹ the same way, and a plain left click on it collapses that zone as the icon's click does; Blank, the default, leaves the extension empty (SPEC-FURL-2026-11-19-002, ADR-FURL-2026-11-19-001).
  - Given Hidden shown and lines on, Then the hidden divider is 9 pt wide with the line image
  - Given lines off, Then it is 1 pt with no image
  - (neg) Given Hidden collapsed, Then no line is drawn; Given Always hidden shown and no reading of an item in it, Then its divider is 1 pt with no line
  - Draft: implemented. Check: unit (`ZoneLayoutTests`, `ZonesControllerTests`).
- **HIDE-11** [SHOULD] WHEN the user presses the shortcut bound to hiding NookBar's own icon, NookBar toggles the icon's visibility, and it hides the icon only while that shortcut is bound. Slice 7: the icon hides by its length, 0 with no image and its button off, never by `NSStatusItem.isVisible` (`ADR-FURL-2026-11-21-003`), and the zones stay as they are; it hides only while that shortcut is registered.
  - Given a working shortcut and the icon shown, When pressed, Then the icon's length becomes 0 with no image and the zones do not change
  - Given NookBar is launched again while the icon is hidden, Then Settings opens (single-copy handover)
  - (neg) Given no shortcut is bound, When the user turns Hide icon on, Then the setting is refused with a message
  - (neg) Given the icon saved hidden and its shortcut not registered at launch, When NookBar starts, Then the icon shows
  - Draft: implemented (no default binding). Gate: G8.
- **HIDE-12** [MUST] NookBar marks items macOS does not let move as locked, shows a lock beside them in Settings › Menu Bar, and never plans a move for them: MenuBarAgent's system items (macOS 27), and the items with the Accessibility identifier `com.apple.menuextra.clock` or `com.apple.menuextra.controlcenter` that `com.apple.controlcenter` or `com.apple.systemuiserver` lists (macOS 26). Siri is not locked: S0 did not show that it cannot move (slice 4).
  - Given item com.apple.menuextra.clock, Then it shows a lock and cannot be a drag source or target zone member except Visible
  - Given Siri proves immovable in a later measurement, Then it is added to the data list
  - (neg) Given a movable item with the title 'Clock' from another app, Then it is not locked (match by Accessibility identifier first)
  - Draft: partial (Siri missing). Check: snapshot, unit (`LockedItemTests`, `MenuBarModelTests`).
- **HIDE-13** [MAY] WHERE the user enables Compatibility mode for an app, NookBar hides that app's item by writing the item's NSStatusItem preference keys in the app's own defaults domain, backs up the old values first, and restores them when the mode is turned off or NookBar quits.
  - Given Compatibility on for app X, When enabled, Then the original NSStatusItem Visible and Preferred Position values are saved to a backup file before any write
  - When turned off or on quit, Then the values are restored and the backup removed
  - (neg) Given no per-app approval, When any write is attempted, Then it is refused
  - (neg) Given a sandboxed target whose preferences live in its container, Then NookBar reports it cannot reach them and writes nothing
  - Draft: missing. Check: snapshot.
  - Not built in slice 14 (Q3 of SPEC-FURL-2026-11-10-005): G10 found the dividers sound in four apps, and writing another app's defaults breaks product rule 6; it needs its own record first.
- **HIDE-16** [MUST] WHEN NookBar quits (menu, Command-Q, SIGTERM, SIGHUP or SIGINT), NookBar keeps the zones the user chose, removes all its status items and deletes the session marker, and the process ends within 2 s of the signal, so no item stays out of view because of NookBar. Slice 4 split the held concealment and the held Command-drag off into HIDE-34. Slice 6: all its status items are the five of the zones and the user's spacers, group buttons and widgets; the log says how many of each it removed.
  - Given zones collapsed, When SIGTERM, SIGHUP or SIGINT arrives, Then within 2 s the process ends, the log says it removed NookBar's 5 status items, and session.lock is gone
  - (neg) Given a copy that collapsed and quit normally, When the next copy starts, Then its first reading lists exactly NookBar's 5 items, none left over
  - Draft: implemented for SIGTERM (skeleton has TerminationSignal). Check: smoke, unit (`TerminationSignalTests`). Gate: G5.
- **HIDE-34** [MUST] WHEN NookBar quits while it holds a concealer assertion or a Command-drag, it invalidates the assertion and posts the mouse-up before it removes its items (split from HIDE-16 in slice 4; slice 5 releases a held drag before the items go, the concealer comes with slice 14).
  - Given the concealer holds an assertion, When quit runs, Then the assertion is invalidated before exit
  - (neg) Given a held Command-drag, When quit runs, Then a mouse-up is posted first, once
  - Draft: implemented for the drag. Check: smoke, unit.
- **HIDE-17** [MUST] Every launch starts with every zone shown. WHEN the session before ended normally, NookBar collapses the zones back as the user left them once AppKit shows its items placed and in order and the launch scan has answered, failed or timed out, with or without Accessibility; a launch scan that answered but that NookBarScanner's 500 ms deadline cut short ends the launch with its retry, which reads every zone still shown, so that NookBar has a full reading from launch (`SPEC-FURL-2026-11-20-003` R9). WHEN NookBar starts and session.lock exists for a session that ended, NookBar keeps every zone shown until the user collapses one, marks the layout unsettled (`layoutUnsettled`, which only pauses recording until slice 5 clears it), says so in Settings › Menu Bar for that launch, logs 'Started after an unclean session', and rewrites the marker (slice 4).
  - Given session.lock holds a stale pid (fake), When NookBar starts, Then dividers are at shown length, the notice appears, layoutUnsettled is true and nothing collapses by itself
  - Given smoke kills a copy with its zones collapsed (kill -9), When the next copy starts, Then it logs the abnormal end, keeps every zone shown, and its first reading lists NookBar's 5 items and the same items of other apps as the first copy's (G5 measured the items back within 0.22 to 0.55 s)
  - (neg) Given a normal quit with zones collapsed, When NookBar starts again, Then no notice appears and the zones collapse once its items are placed
  - (neg) Given the marker cannot be written, Then NookBar still starts all shown and logs the error
  - (neg) Given the launch's scan waits behind another scan and is replaced by an app opening, When that scan ends, Then the zones collapse back all the same
  - Given the launch scan answers with an app not reached, When its retry ends, Then the zones collapse back, and not before
  - Draft: implemented (kill -9 untested). Check: smoke, unit (`ZonesControllerTests`, `HidingSettingsTests`). Gate: G5.
- **HIDE-18** [MUST] NookBar gives every item one identity, defined once in NookBarCore and used by layouts, profiles, rules, shortcuts and search (ADR-FURL-2026-11-06-001): for its own items the identifiers it set on them; for another app's item the bundle of the app whose Accessibility lists it, with the item's identifier when that app lists one item (else the bundle alone), or its identifier, description or title, in that order, when it lists several, the whole key at most 256 characters; MenuBarAgent's items are system items that no arrangement holds. It never derives an identity from the owning process or window, and any other item, such as two unnamed items of one app or two with the same name, gets a temporary key that nothing saves.
  - Given com.apple.controlcenter lists several items and one is titled 'Wi-Fi', Then its identity is com.apple.controlcenter/Wi-Fi
  - Given S0's reading of this Mac (seven apps with one item each, five of them unnamed, and three unnamed MenuBarAgent items), Then the seven are named by their bundles and the three are system items
  - Given an app that lists two unnamed items, Then both get temporary keys
  - (neg) Given an item known only by position, When a layout, profile, rule or shortcut would save it, Then the temporary key is refused
  - Draft: implemented, partly untested. Slice 1 split the reading off into HIDE-33 (2026-11-06). Check: unit. Gate: G3.
- **HIDE-19** [MUST] NookBar saves a layout only when every item that is not a system item has a stable identity and the layout is settled: the set of items, system items included, has not changed for 25 s, since macOS 27.2 kept laying the bar out for about 21 s (finding 12). Otherwise it keeps the saved layout and says why. The decision is NookBarCore's (slice 1); slice 3 makes it on every scan and says why, in Settings › Menu Bar and the log, and the first saving comes with slice 5, which has an arrangement to save (owner, 2026-11-07). From slice 4 it also holds for a reading that began or ended while a zone was collapsed or changing (`zonesCollapsed`: a collapsed zone's items are out of it), while NookBar's icon or a divider is missing from it, and while the layout is unsettled after an unclean session (`recordingPaused`). Slice 5 saves: a reading the decision records updates the active profile in `profiles.json`, its keys taking their zone and order while keys it lacks stay at the end of their zones, and the first one makes the profile `Everyday` (PROF-01); the settle clock counts only readings taken with every zone shown (finding 23); the user's Apply and Keep This Layout save their full reading without the 25 s.
  - (neg) Given a system item appeared 24 s ago, When a scan completes, Then nothing is saved until 25 s have passed
  - Given one item known only by position, When a scan completes, Then the active profile is not updated and new items are not moved
  - Given all items are named and not unsettled, Then the arrangement is saved
  - (neg) Given recordingPaused is true, Then nothing is saved even when names are stable
  - (neg) Given a full-screen video that takes the main display's Menubar window off screen, When a scan runs, Then nothing is saved and no item counts as moved, added or removed
  - Draft: implemented. Check: unit (`LayoutSaveGateTests`, `ScanScheduleTests`, `ProfileTests`, `LayoutControllerTests`), smoke. Gate: G3.
- **HIDE-20** [SHOULD] WHERE the macOS 27 concealer is available and accepted by the system, NookBar conceals Hidden and Always hidden items by bundle identifier through it instead of lengthening dividers.
  - **Rejected (`ADR-FURL-2026-11-21-003`, `SPEC-FURL-2026-11-16-005`)**: Re-tested on 2026-11-16 on macOS 27.2 (`26B123`) with `[NSNumber]` raw values `0...8` (`Zones.allowedRawValues(from:)`) in Debug `ProbeConcealer`; `MenuBarClientCore` still hides Spotlight (`com.apple.MenuBarAgent`). NookBar uses AppKit divider lengths (`HIDE-31`) only and keeps `ProbeConcealer` as empirical test evidence with zero `MenuBarClientCore` linkage in shipped binaries.
  - Given macOS 27 and a successful probe, When zones are collapsed, Then one assertion holds the allow-list of everything not hidden
  - Given MenuBarAgent's own items (the clock, Control Center), When the allow-list is built, Then they are named as system items, since S0 found that bundle identifiers do not keep them
  - (neg) Given an allowed item hides while another item of the same app appears, When NookBar checks the assertion, Then it still sees the item go, because it matches each allowed item by its frame rather than counting an app's items, and its check never pauses for a picture
  - Given an assertion already active, When the set changes, Then a new assertion is activated before the old one is invalidated
  - (neg) Given the completion handler returns an error, Then NookBar falls back to dividers and logs the error
  - Draft: implemented (unverified on hardware). Check: measure, unit. Gate: G6.
  - Not built in slice 14 (Q2 of SPEC-FURL-2026-11-10-005): G6 is partly, since MenuBarAgent takes the assertion from a Debug build but hides NookBar's own items, and bundle identifiers do not keep Apple's items; no concealer code ships until G6 passes for the build that ships (`make probes PROBE=G6-activate`, the owner's).
- **HIDE-21** [MUST] NookBar keeps every private call inside one NookBarPlatform adapter behind a Core port, probes availability at runtime, treats any failure as unavailable, uses the divider route then, and lists each private symbol in the spec.
  - Given macOS 26 with no MenuBarClientCore, Then the port reports unavailable and dividers are used
  - Given the classes load but activation errors, Then the port reports unavailable for the session
  - Given a fake port in unit tests, Then Core and UI run without the private framework
  - (neg) Given NookBarUI sources, Then none import the adapter or name a private symbol (UIBoundaryTests)
  - Draft: implemented. Check: measure, unit. Gate: G6.
- **HIDE-22** [MUST] WHEN NookBar's own moves leave items away from the active profile (a failed drag, Focus Mode, a rule's reveal, Clean Setup), NookBar stops saving layouts, persists that state in settings, and resumes only after the bar matches the profile again or the user presses Restore. Slice 5: the flag is written at once after a run that posted a drag ends away from the saved layout; a full reading that matches clears it (recording being paused is no condition), so do a Restore or an Apply that ends matching and Keep This Layout, which saves the bar as it is; with no layout saved, the first full reading clears it. A run that moved other apps' items and then has no reading it can trust, as when Mission Control stays open or the main display's menu bar stays hidden past its wait (HIDE-24), or Stop or quitting comes during that wait, writes the flag too, as quitting after a drag does; the retry of a notch run left so clears it once it leaves the bar matching the profile (HIDE-08, `SPEC-FURL-2026-11-21-006`); a run that ends so after drags that only repaired NookBar's own controls does not write it, though quitting still flags any run that dragged (SPEC-FURL-2026-11-18-006).
  - Given a drag fails midway, Then layoutUnsettled is written to settings before the next scan
  - Given NookBar crashes then restarts, Then recordingPaused is true at launch
  - Given the scan matches the profile, Then recording resumes and the flag clears
  - (neg) Given isArranging is true, Then no layout is recorded from scans taken meanwhile
  - Draft: implemented. Check: unit (`LayoutControllerTests`, `ArrangementSectionTests`), smoke.
- **HIDE-23** [MUST] WHEN AppKit shows NookBar's items out of order (the always-hidden pair, then the hidden pair, then the icon), a pair whose divider and extension do not touch, or the icon, a divider or an extension turned off or not placed, NookBar stops hiding, shows every zone, refuses to collapse until a check finds them right again, and says so in Settings › Menu Bar and the log. Once every zone shows, it reads the bar once in each such episode of its items out of order, so that it can put them back in order, at most three times in ten minutes; it judges its windows only once no mouse button is held, or after 30 s of a button held, since a ⌘-drag in the bar moves them as the dragged item passes (ADR-FURL-2026-11-17-004, SPEC-FURL-2026-11-19-001). It checks before each collapse and whenever one of its items' windows moves or is covered, and judges only windows that have stopped moving (finding 31): a move that reads out of order counts once a second look, 300 ms later, finds the same; a collapse asked on frames out of order while a change of the zones runs flags nothing and waits for that change's check, which makes it once the items read in order; a collapse asked on frames out of order with no change under way, and a change's own check that reads them so, take the same second look, after a re-length when the windows moved to a display of another width with fewer than two displays known, or after 600 ms, twice that wait, from a reading not judged on a narrower display's bar until one in order, as when they come back from that bar (HIDE-31, `SPEC-FURL-2026-11-21-009`), and only a problem already standing refuses a collapse at once (13:39:42 on 2026-11-19, R5 of SPEC-FURL-2026-11-19-005): such a collapse is the user's choice, so a look that refuses it returns as the recovery below, a look that finds an item turned off or not placed while a collapse waits flags it at once, and the log names the check that first read the items out of order with the widths of the windows' display and of the lengths; and a new change drops the pending check of the one before it, with any collapse that waited for it. Once a check finds them right again with no run of arranging holding the zones, the zones go back to the user's choice, with the leases still held and through the checks of any collapse, and a zone the user opened collapses again after the delay; this recovery happens once in an episode, until the user's next change, the launch's restore or a display's record (owner, 2026-11-19: "nó còn ko tự đóng như bên màn LG nữa cơ"; SPEC-FURL-2026-11-19-003). WHILE NookBar's windows are on a display narrower than the widest with a zone collapsed with its long pair, that bar's readings of the pair, out of order, unplaced or kept at their old place, are no problem: NookBar judges there only an item turned off or not made, clears no problem, and judges again on the widest display's bar, where a long item kept at its old place is a drop (HIDE-31, `SPEC-FURL-2026-11-21-009`). WHEN macOS hides the icon for lack of room, the order right, the zones keep their state and Settings › Menu Bar says so, with Show Hidden Items (owner, 2026-11-08). An icon not drawn while Mission Control is open, which leaves the menu bar on screen, is covered, not out of room: the look waits until Mission Control has closed and comes once more a second later before it decides (finding 35, SPEC-FURL-2026-11-13-002).
  - Given the always-hidden divider is right of the hidden divider (user dragged it), When the user clicks to collapse, Then both dividers stay at shown length and the notice says they are out of order
  - Given the icon turned off (isVisible false), Then every zone shows; Given an extension the user turned off in System Settings, Then every zone shows and NookBar leaves it off
  - (neg) Given the order is right, Then collapsing proceeds; Given the icon is not drawn but the order is right, Then the zones keep their state
  - (neg) Given Mission Control open over NookBar's icon for 6 s, Then no "no room" line or notice; Given it closes with the icon still not drawn, Then "no room" at the second look after it closed
  - Draft: implemented. Check: unit (`ControlCheckTests`, `ZonesControllerTests`).
- **HIDE-24** [MUST] WHEN a drag would start while Zoom is on, Mission Control or Spotlight covers the screen, or the Space is changing, NookBar refuses the drag with a reason. Slice 5 fixed the numbers: Zoom (`UAZoomEnabled`); the main display's Menubar window off screen; Mission Control as a window of WindowManager at level 19 (`kCGUtilityWindowLevel`) or above, or of the Dock above level 20 (`kCGDockWindowLevel`), covering at least 90 % of a display, since on macOS 27.2 WindowManager draws Mission Control and the Dock keeps a display-wide window at level 20 at idle (finding 24, ADR-FURL-2026-11-13-001); a Spotlight window with area: any window of Spotlight (`com.apple.Spotlight`, macOS 26), or Siri AI's window at layer 23 (`com.apple.campo`), the ⌘-Space field on macOS 27.2 (finding 36); a Space change less than 1 s ago; and it waits up to 2 s in all for an open menu or a mouse in use (the left button down, or the pointer moved in the last 0.3 s), whether the check before the drag finds it or the dragger's own check just before it presses, which then counts the mouse as in use for 0.3 s and tries again (SPEC-FURL-2026-11-13-003). A run uses no reading of the bar that began or came back while Mission Control was open. A run that drags also uses none taken while the main display's menu bar was hidden, as in a full-screen app's Space. Such a reading holds none of NookBar's items (finding 35; the notch move of 2026-11-21 at 15:03). The run waits for both to clear, up to 10 s in all per run, a reading dropped meanwhile counting 100 ms, logs how long, and reads again. Past that it ends blocked by what blocked at the last look: Mission Control, or the menu bar hidden when both did. It saves nothing from the bar (SPEC-FURL-2026-11-18-006, SPEC-FURL-2026-11-21-006).
  - Given UAZoomEnabled() is true, Then the move throws blocked('Zoom is on')
  - Given a WindowManager window at level 19 over a display, as Mission Control on macOS 27.2, or a Dock window the size of a display above level 20, Then blocked (Mission Control); the Dock's own display-wide window at level 20 and WindowManager's at the desktop level are not
  - Given Siri AI's window at layer 23 with area, as the Spotlight field on macOS 27.2, Then blocked (Spotlight); its layer-0 window is not
  - Given Mission Control opens right after a drag and closes 3 s later, Then the run reads the bar again and ends done; Given it stays open, Then the run ends blocked (Mission Control) after 10 s of waiting
  - Given the dragger's own check finds the pointer moved once, Then the drag is tried again 0.3 s later; Given it finds it moved at every try, Then blocked (mouse in use) after 2 s of waiting in all
  - (neg) Given none, Then the drag proceeds
  - Draft: implemented (heuristic). Check: unit (`DragSafetyTests`, `DragGuardTests`, `LayoutControllerTests`); Mission Control measured on 2026-11-13 (finding 24), Siri AI's Spotlight field and readings under Mission Control on 2026-11-16 (findings 35 and 36); owner for a Spotlight refusal and a run that waits for Mission Control.
- **HIDE-25** [MUST] WHEN a Space change, an error, or quit interrupts a drag, NookBar posts the mouse-up at the start point, restores the pointer, and reports the move failed. Slice 5: it drags back to the start first, releases there with ⌘, once.
  - Given a Space switch at step 7 of 20, Then mouse-up is posted at the start and the pointer is restored
  - Given quit during a drag, Then releaseDrag posts the mouse-up once
  - (neg) Given no drag is held, Then releaseDrag posts nothing
  - Draft: implemented. Check: unit (`EventDraggerTests`, `LayoutControllerTests`).
- **HIDE-26** [SHOULD] WHERE the user picks an icon style in Settings › Menu Bar (NookBar's logo, the default, or chevron, ellipsis, lines, sparkles, circle), NookBar draws it (`chevron.left`, `ellipsis`, `line.3.horizontal`, `sparkles`, `circle.grid.2x1.fill`), rotating only the chevron (owner, 2026-11-08: the logo stays the default as a sixth style).
  - Given style ellipsis, Then the symbol is ellipsis and expanding does not rotate it
  - Given chevron and expanded, Then it is rotated by pi
  - (neg) Given an unknown stored style value, Then the logo is used
  - Draft: implemented. Check: snapshot, unit (`IconStyleTests`, `StatusItemControllerTests`).
- **HIDE-27** [SHOULD] WHEN a zone opens or closes, NookBar sets each divider and extension length at once in one synchronous step (`animated: false`, cancelling any running spring) for normal user, hover, scroll, lease, restore, and shortcut transitions, while animating `beginArranging()` / `endArranging()` (`cause == .arranging`) along `SpringCurve.dividers` (respecting Reduce Motion) via `LengthAnimation` (`SPEC-FURL-2026-11-17-002`, `ADR-FURL-2026-11-21-003`), while still holding `isChanging` through the 300 ms `settleTime` before `ControlCheck` and `HIDE-10` line drawing (`finding 31`), retrying `.placing` up to `3 × 50 ms` before flagging `.notPlaced`, and settling `layoutStates` changes including `.allShown`.
  - Given collapsed zones (`1080 pt`), `reduceMotion` `false`, and a `FakeTicker`, When `toggleHidden` runs, Then lengths apply in 1 synchronous step (`ticker.isRunning == false`) and lines draw after `settleTime`; When `beginArranging()` / `endArranging()` run, Then `LengthAnimation` animates across spring frames while an interrupting `.click` cancels the spring and finishes in 1 frame.
  - (neg) Given a macOS window slide while `isChanging` settles back into touching order before `settleTime` ends, When `ControlCheck` runs, Then no false `outOfOrder` is reported.
  - Draft: updated on 2026-11-17 (`SPEC-FURL-2026-11-17-002`, `ADR-FURL-2026-11-21-003`). Check: unit (`ZonesControllerTests`, `ZonesWhileBarMovesTests`, `LengthAnimationTests`).
- **HIDE-28** [SHOULD] WHEN the Hidden zone opens or closes and the icon style is the chevron, NookBar turns the chevron half a turn with a CASpringAnimation (stiffness 250, damping 18, mass 0.8), or sets it at once with Reduce Motion.
  - Given collapsed to expanded, Then the layer ends at rotation pi
  - Given Reduce Motion on, Then no animation is added
  - (neg) Given a non-chevron style, Then no rotation
  - Draft: implemented. Check: unit (`StatusItemControllerTests`).
- **HIDE-29** [MUST] NookBar tags every synthetic event it posts with one fixed 64-bit value in kCGEventSourceUserData (proposed 0x4E4F4F4B, ASCII NOOK), defined once in NookBarCore, and ignores events that carry it. Slice 5: only `EventDragger` creates and posts events, left mouse events only, with Accessibility (ADR-FURL-2026-11-08-003); NookBar's icon ignores a tagged click; Debug and measure builds record drags and post nothing unless started with `-NookBarDrags post`, which only the owner passes while watching, and `make smoke` and `make measure` pass `-NookBarDrags record`. Slice 6 (ADR-FURL-2026-11-19-002): `EventDragger` also posts delegated clicks, a left or right mouse down and up with no modifier flags; Debug and measure builds record them too unless started with `-NookBarDrags post`.
  - Given a posted drag event, Then its eventSourceUserData equals the tag
  - Given a monitor receives an event with the tag, Then it is dropped
  - (neg) Given an untagged event, Then it is processed normally
  - Draft: implemented with the old product's value. Check: unit (`EventDraggerTests`, `SyntheticEventTests`, `StatusItemControllerTests`, `ScanBoundaryTests`), smoke.
- **HIDE-30** [MUST] WHILE Accessibility is not granted, NookBar still shows and hides its zones through dividers, but does not scan names, post events, move items or save layouts, and shows a notice with a button to the Privacy settings; WHEN it is granted, NookBar rescans within 1.5 s. It sees the grant by reading its check every second while a NookBar window on screen shows Accessibility as not allowed (Settings › Menu Bar or Permissions, the welcome window's permissions step), and otherwise when it next becomes active; it listens for no undocumented notification (owner, 2026-11-07).
  - Given no Accessibility, When the icon is clicked, Then the zone toggles
  - Given no Accessibility, When Focus Mode is toggled, Then it is refused with the notice
  - Given the grant arrives, Then the notice clears and a rescan runs
  - (neg) Given no Accessibility, Then no CGEvent is created
  - Draft: implemented. Check: owner, snapshot, unit.
- **HIDE-31** [MUST] NookBar collapses a zone with a pair: its divider and an extension item that touches it, either way round, grown so that the pair's right item fits and its left item no longer does and macOS takes it and everything on its left out of view (S0 G1 with two dividers; owner, 2026-11-08). With one display, or while the displays are unknown, both items take the working length of the display AppKit puts NookBar's items on. With two or more displays, both items take the widest display's working length (1080 pt for a 2560 pt display), whichever display NookBar's windows are on, since MenuBarAgent draws its « on that bar for an uneven pair and never for an even one (finding 38); the bar of a narrower display, in use or not, may then show the zone's items that fit there (owner, 2026-11-21: "Không đổi cặp nữa"; `SPEC-FURL-2026-11-21-009`, `ADR-FURL-2026-11-21-003`). The uneven pair of `SPEC-FURL-2026-11-20-001`, 637 and 1080 pt by role, stays only for the probes that measure it (G11). When a complete on-screen reading (`isComplete && mainMenuBarOnScreen && !zonesCollapsed`) confirms `hasAlwaysHiddenOccupants(saved:) == false`, Always hidden stays uncollapsed at `1 pt` divider / `0 pt` extension (`SPEC-FURL-2026-11-16-005`), while unread/off-screen/collapsed (`nil`) or occupied (`true`) Always hidden still collapses with the pair. Left of `alwaysHiddenDivider`, another app's named item counts only when the saved layout of the profile in use keeps it in Always hidden, by its own key, or by the other key form of the same app (HIDE-18) only when its own key is in no zone of that layout; an item NookBar cannot name (`.temporary`), a `.system` item, a locked item and the user's own items (`.own`) always count, NookBar's five items never do, and without a saved layout, while Focus Mode or Clean Setup is on, or while the profile's layout holds no key, every item counts. When the saved layout changes, NookBar counts again on the last reading that counted. While Always hidden is compact and still shows items it does not count, a click left of NookBar's items does not collapse Hidden (HIDE-03), and the room for Hidden (HIDE-05, HIDE-06) counts those items too (`SPEC-FURL-2026-11-21-001`, `ADR-FURL-2026-11-21-003`). The working length starts at 90 % of 1200 pt times the display's width over 2560 pt, never above 1200 pt (1080 pt on a 2560 pt display, 637 pt on 1512 pt), and drops 10 % each time AppKit shows a long item dropped, at most five times per width in a session; after that NookBar shows every zone and stops collapsing on that width. A drop lowers the widest width's length while two or more displays are connected, else the one display's; both items take the lowered length. AppKit's 10 000 pt limit is never approached. WHILE NookBar's windows are on a display narrower than the widest and a zone is collapsed with its long pair, that display's bar drops the pair, reads it unplaced or out of order, or keeps a long item at its old place (findings 37 to 39): NookBar judges none of it there, reads only an item turned off or not made, lowers nothing and shows no zone for safety, and judges its items again on the widest display's bar, where a long item kept at its old place is a real drop (`SPEC-FURL-2026-11-21-009`). Each change records the width its lengths were set for; WHEN macOS moves NookBar's windows to a display of another width with no display change, as Control Center does when another display's menu bar becomes the active one, the lengths stay while two or more displays are connected; with fewer known, NookBar sets that width's pair on the same zones before it judges their order or a drop, unless every zone shows, with no zone shown for safety meanwhile, and stops after three such re-lengths in a row that still find another width; items still out of order then show every zone (HIDE-23, `SPEC-FURL-2026-11-19-003`, `SPEC-FURL-2026-11-21-009`). A drop lowers the length of the width it was set for, and a drop seen after the width changed lowers nothing (finding 37, SPEC-FURL-2026-11-19-003).
  - Given a 2560 pt main display, When Hidden collapses, Then its divider and extension are 1080 pt; Given AppKit shows the extension dropped, Then the length becomes 972 pt and is applied again
  - Given two displays, 2560 pt and 1512 pt wide, with NookBar's windows on the 2560 pt display, When Hidden collapses, Then its divider and extension are 1080 pt, the items on its left are out of view on that display's menu bar, and MenuBarAgent draws no « there
  - Given the same displays with the windows on the 1512 pt display, When Hidden collapses, Then its divider and extension are 1080 pt, the 2560 pt display's menu bar shows no «, and the 1512 pt display's bar may show the items on its left that fit there
  - Given Hidden collapsed with the windows on the 2560 pt display, When macOS moves them to the 1512 pt display's menu bar and that bar reads NookBar's items out of order or unplaced, Then NookBar sets no length, logs no `relength` and shows no zone for safety
  - (neg) Given the only item left of the always-hidden divider is another app's item that the saved layout keeps elsewhere or does not know, When a complete reading is taken, Then Always hidden stays at 1 pt / 0 pt and the item shows while Hidden shows
  - (neg) Given the 1512 pt display in use with Hidden collapsed, When its bar keeps the 1080 pt items at their old place over the icon, Then NookBar sets them aside: no drop, no lowering, no zone shown; When an item is turned off there, Then every zone shows
  - (neg) Given any length request, When smoke reads NookBar's log, Then AppKit's 'attempt to set length of status bar item' warning never appears
  - Draft: new (the adversarial check found AppKit's length limit in the dyld cache; S0 measured the real limit). Check: smoke, unit (`DividerLengthTests`, `MenuBarReadingTests`, `ZonesControllerTests`, `ZonesAcrossDisplaysTests`). Gate: G1.

- **HIDE-32** [MUST] NookBarCore lays the bar out, left to right, as always-hidden items, the always-hidden divider with its extension (either way round), hidden items, the hidden divider with its extension (either way round), NookBar's icon and visible items; an extension is always on, 0 pt while its zone shows (owner, 2026-11-08), or 9 pt with its arrow when the gap beside the divider is Arrow (ADR-FURL-2026-11-19-001), and never moves. It plans the fewest Command-drags from the bar as it is to an arrangement: items on a longest common subsequence stay, order counts inside all three zones (`Visible`, `Hidden`, and `Always hidden` per `SPEC-FURL-2026-11-16-005`), an item entering another zone goes to its target slot, an item the arrangement does not know goes to the new-item zone unless the arrangement knows its app by a key of the other form (HIDE-18), user spacers, groups, and enabled widgets participate in per-profile arrangements via `ItemIdentity.arrangementKey` (`com.lucasvu-labs.nookbar/<kind>.<uuid>`, `SPEC-FURL-2026-11-18-001` / `ADR-FURL-2026-11-18-001`), and NookBar's five control items, system items and locked items never move. It refuses when an item is known only by position, when NookBar's dividers are missing or out of order, or when the reading began or ended while a zone was collapsed, since a collapsed zone's items are out of it (slice 4).
  - Given Visible a b c d and the target a c b d, When planned, Then exactly one move
  - Given A Visible and Hidden empty, When the target puts A in Hidden, Then one move drops A right of the always-hidden divider
  - (neg) Given the always-hidden divider right of the hidden divider, When planned, Then it is refused; Given a reading taken while Hidden was collapsed, Then it is refused with zonesCollapsed
  - Draft: split from HIDE-01 (slice 1, 2026-11-06). Check: unit.
- **HIDE-33** [MUST] NookBarScanner reads each item's identity from Accessibility (the bundle of the app that lists it, its identifier, description and title, and its frame), never from the owning process or window, and NookBar finds its own items by the identifiers it set, refusing the placeholder positions AppKit reports for them. NookBar's icon carries `com.lucasvu-labs.nookbar.icon` from slice 3, and its dividers and extensions their own identifiers from slice 4 (finding 17). For its own checks, NookBar reads its own items' places from AppKit's frames of their windows, which need no permission, once they are away from the placeholder (finding 18).
  - Given Control Center hosts every item (macOS 26) or the Window Server draws the bar (macOS 27), When items are scanned, Then they are named from Accessibility, never from the owning process
  - Given AppKit reports NookBar's own items at one placeholder x, When matching, Then those positions are refused and NookBar's own identifiers are used
  - (neg) Given an unnamed MenuBarAgent item, such as the microphone indicator that S0 saw come and go, When it is read, Then it is a system item and no profile names it
  - Draft: split from HIDE-18 (slice 1, 2026-11-06). Check: unit. Gate: G3.

### Secondary bar, groups and spacing (BAR)

A floating, non-activating panel below the menu bar holds what does not fit or stays hidden; clicking an item there reveals the item and clicks it in the real menu bar. Spacers, group buttons and widgets are NookBar's own status items.

- **BAR-01** [MUST] WHEN the secondary bar opens, NookBar shows it in a borderless NSPanel created with the nonactivatingPanel style, level .floating (3), canBecomeKey and canBecomeMain false, joining all Spaces and full-screen Spaces, so that NookBar does not become the active app. Slice 6 (SPEC-FURL-2026-11-09-007): `SecondaryBarPanel`, also `ignoresCycle`, with its content in AppKit so that a cell takes the first click of a panel that is not key.
  - Given Safari is frontmost, When the bar opens, Then Safari stays frontmost and the panel's window layer is 3
  - Given the bar is open and Safari is frontmost, When the user types, Then no key event reaches NookBar (neg: the panel never becomes key)
  - Given the user clicks empty padding of the bar, When the click lands, Then NookBar stays inactive (neg)
  - Draft: implemented (no test). Check: smoke, snapshot, unit.
- **BAR-02** [MUST] WHEN the bar opens, Screen Recording is already granted and pictures are on, NookBar shows each member item's last picture, captured from its display's menu bar with ScreenCaptureKit at the display's pixel scale while the item was on screen; for an item never seen on screen, or without the permission, it shows the icon of the app the item's identity maps to, or a generic menu bar symbol, and it never prompts by itself. Slice 6: the members are items with a stable key in the zones the last reading with every zone shown placed them, whose app runs; system items and items known only by position are not listed (Q4), so a member never needs a generic picture for an unnamed item. Under `ADR-FURL-2026-11-17-001`, NookBar auto-enables `itemPictures` once Screen Recording is granted unless the user explicitly opted out (`itemPicturesChosen == true`), captures in one ScreenCaptureKit pass prioritizing the isolated `Menubar` window with display-exclusion fallback, separates positional `.system` captures into `systemPictures` for Settings › Menu Bar alone, and preserves contrast across Light and Dark appearances via `needsContrastingBacking`; a capture that ends after the zones began to collapse is dropped, and turning pictures off forgets both `pictures` and `systemPictures`.
  - Given Screen Recording is granted and capture is on, When the bar opens with a 22x24 pt item on a 2x display, Then its picture is 44x48 px (frame x pointPixelScale)
  - Given Screen Recording is not granted, When the bar opens, Then icons show and no permission prompt appears and SCShareableContent is not called (neg)
  - Given an item is known only by position, When its icon is chosen, Then a generic symbol shows, never Control Center's icon (neg)
  - Given capture fails for one item, When the bar draws, Then the other items keep their pictures (neg)
  - Draft: implemented (crop maths tested only; scale hard-coded at 2.0). Check: owner, unit. Gate: G7.
- **BAR-03** [MUST] WHEN the user clicks an item in the bar, NookBar closes the bar, reveals the item's zone through a lease, waits until the item's frame is on screen and clear of the front app's menus and the notch, then posts a left (or right) mouse down and up at its centre carrying NookBar's fixed event tag, so that the item's menu opens under the item in the menu bar. Slice 6 split it (D9, ADR-FURL-2026-11-19-002): a click is refused first, posting nothing and showing no zone, without Accessibility or macOS's leave to post, in a copy that records, while NookBar's items are not placed or in order, while NookBar is moving items, or under a drag block that does not pass, and the bar stays open with the reason (Open Settings for Accessibility); otherwise the bar closes, the zone shows through a lease at once, without the spring (finding 27), NookBar reads the bar from when the zone settles, a reading 100 ms after each reply, starting readings for 0.5 s from the settling and at least two, and clicks only an item a reading shows on the menu bar of the display that holds it, right of the front app's menus there and outside that display's notch, with no modifier flags, and, with more than one display, only while NookBar's icon window is on that display (SPEC-FURL-2026-11-19-004): the first display compares the menus' end as read, another display compares it when it lies there and otherwise takes its notch's right edge as the menus' end, or with no notch counts the item as under the menus; an item that does not come into view ends the lease and reopens the bar with the no-room notice, and an item the last reading that worked does not hold ends it with the not-shown notice, which names this display's menu bar and the way to the item: from the other display's menu bar, or Visible in Settings › Menu Bar.
  - Given a hidden item and Accessibility granted, When its icon is clicked in the bar, Then the zone slides open, one tagged down/up pair is posted at the item's centre and the item's menu opens under it
  - Given Accessibility is not granted, When an icon is clicked, Then no event is posted, the zone is unchanged and a notice offers Open Settings (neg)
  - Given the item is still off screen after about 0.5 s of retries, When the click is due, Then no event is posted, the zone is restored and a notice says there was no room (neg)
  - Given the user holds Command, When NookBar posts the click, Then the event flags are empty (neg)
  - Draft: implemented (ItemClicker, NookBarModel.click; posts to cghidEventTap and warps the pointer back at once). Check: owner, unit. Gate: G4.
- **BAR-04** [MUST] WHEN the bar shows its members, NookBar lays them out in one row and sizes the panel to it (`SecondaryBarLayout.size`), never wider than the display minus 8 pt margins; a row wider than that scrolls sideways, by the trackpad's swipe or the mouse wheel (10 pt a line), and opens at its right end; with no members it shows a localized empty message. Slice 6 + `SPEC-FURL-2026-11-17-006`: cells are sized to Retina `1:1` `pointScale` (`16` to `220 pt` wide × `26 pt` tall, `24 pt` when unknown), `4 pt` apart with `8 pt` of padding on adaptive indigo glass with `"App – Item"` tooltips and continuous `6 pt` hover/press pills. `SPEC-FURL-2026-11-20-003` / `ADR-FURL-2026-11-21-003` replaced the rows with the scrolling row.
  - Given 3 members, When the bar opens, Then its width is the width of their row, and nothing scrolls
  - Given 0 members, When the bar opens, Then it shows 'No hidden items' (and the Vietnamese text in vi)
  - Given 60 members of 22 pt on a 1512 pt display, When the bar opens, Then it is 1496 pt wide and one row tall, its 1556 pt row scrolled to the right end (neg: never off screen)
  - Given that bar, When the mouse wheel turns up three lines, Then the row moves 30 pt towards its left end
  - Implemented (one row via `SecondaryBarLayout.row`, `RowScrollView` when it does not fit). Check: snapshot, unit.
- **BAR-05** [MUST] WHEN the user adds a spacer in Settings, NookBar creates an NSStatusItem of fixed integer length `8...80 pt` (`SpacerWidth.clamped`, rounded, `16 pt` fallback for non-finite values) and `SpacerStyle` (`blank`, `line`, `dot`) with autosave name `NookBarSpacer-<uuid>`, places it per profile via `ItemKey.ownItem` when dropped in Settings › Menu Bar (`SPEC-FURL-2026-11-18-001`, `ADR-FURL-2026-11-18-001`), and removes it (pruning its key from every profile) when the user deletes it.
  - Given a spacer of 16 pt, When the user sets 44.6 pt and style `line`, Then the item's length is 45 pt with a vertical hairline image
  - Given a stored width of 200 pt or non-finite width, When the layout loads, Then it clamps to 80 pt or 16 pt (neg)
  - Draft: implemented (updated in `SPEC-FURL-2026-11-18-001` from presets to continuous `8...80 pt` + `SpacerStyle`). Check: unit.
- **BAR-06** [MUST] WHEN the user adds an item to a group and the item has a stable identity, NookBar records it as a member and moves it to the hidden zone, remembering its previous zone; WHEN the user removes it from the group, NookBar moves it back to that zone. Slice 6 + `SPEC-FURL-2026-11-17-006`: an item is in one group at most; members are added in Settings › Secondary Bar (with `<= 20 × 20 pt` Retina/app icons in `Add Item`), only while the last reading has no item known only by position (slice 5's move refuses one), and move through the arrangement's queue of slice 5; removing a member or a non-empty group requires full drag permission (`dragRefusal()`), while empty groups delete freely; the group's button opens the bar with its present members.
  - Given a visible item with a stable name and Accessibility granted, When it is added to group 'Work', Then it is in the hidden zone and listed in the group
  - Given an item known only by position, When the user tries to add it, Then it is refused and the pane says why (neg, ADR-FURL-2026-11-06-001)
  - Given Accessibility is not granted, When the user adds an item, Then membership is not saved and the pane offers Open Settings (neg)
  - Given a member leaves the group, When it is moved back, Then it returns to its previous zone
  - Implemented. Check: unit. Gate: G1, G2.
- **BAR-07** [MUST] WHEN a group has members present in the menu bar, NookBar formats the group button's title from `showsName` and `showsBadge` (`buttonTitle(present:)`: `"<name> <count>"` when both are on, empty when `showsName == false` and 0 present, counts above 99 as `99+`), draws the user-selected SF Symbol (`ItemGroup.symbols`), optionally opens the group on hover after `hoverDelay` (`opensOnHover`), and respects custom member ordering (`moveMember`, `SPEC-FURL-2026-11-18-001` / `ADR-FURL-2026-11-18-001`).
  - Given a group with 3 present members, When the scan updates, Then the title is 3
  - Given none present, When the scan updates, Then the title is empty (neg)
  - Given 120 present members, Then the title is 99+
  - Draft: implemented (ItemGroup.badgeCount; no 99+ cap). Check: unit.
- **BAR-08** [SHOULD] WHEN the user applies a spacing (2 to 16) and a selection padding (2 to 12) in Settings, NookBar writes NSStatusItemSpacing and NSStatusItemSelectionPadding as integers to the global preferences domain for the current host and tells the user that other apps pick it up after they restart or after log out; NookBar never restarts other apps or SystemUIServer.
  - Given spacing 8 and padding 6, When Apply is pressed, Then both keys read back as 8 and 6 through the adapter
  - Given spacing 40, When Apply is pressed, Then it is clamped to 16 (neg)
  - Given the write fails, When Apply is pressed, Then a notice shows and the stored setting is unchanged (neg)
  - Draft: implemented (writes to AnyHost; reset also in 'Reset all settings'). Check: owner, unit. Slice 13: the current host only, read back, the previous values put back on a failure (`SystemSpacingError`, domain `NookBar.SystemSpacing`); Reset All Settings leaves the keys alone.
- **BAR-09** [MUST] WHEN the user presses Restore Apple's Spacing, NookBar deletes both keys from every host layer so macOS uses its own defaults, and never writes 16 or 8.
  - Given both keys set, When Restore is pressed, Then both read back as nil
  - Given the keys were never set, When Restore is pressed, Then nothing fails (neg)
  - Given 'Reset all settings' is pressed, Then spacing is untouched unless the user also chose Restore (neg: draft reset it silently)
  - Draft: implemented (writes nil; slider shows 16/8 placeholders). Check: unit.
- **BAR-10** [MUST] WHEN the bar is placed, NookBar puts its top edge at the display's top minus the larger of the measured menu bar height (frame.maxY - visibleFrame.maxY) and safeAreaInsets.top, minus a 4 pt gap, never using a fixed 24 pt.
  - Given the built-in display (frame 1512x982, menu bar 32, safeArea top 32), When the bar opens, Then its top is 36 pt below the display's top
  - Given the external display (menu bar 30, no notch), When the bar opens, Then its top is 34 pt below the top
  - Given a full-screen app hides the menu bar (visibleFrame equals frame) on the notch display, When the bar opens, Then the offset is still at least 32 (neg: never under the notch)
  - Draft: partial (max(bar, 24) + 4; never run on notch hardware). Check: snapshot, unit.
- **BAR-11** [SHOULD] WHEN the user enables a custom widget, NookBar adds an NSStatusItem with an SF Symbol and badge text of at most 12 characters that runs one of five actions (toggle hidden, secondary bar, Quick Search, Focus Mode, Settings) on click. Slice 6 offers three actions, Show or Hide Hidden Items (the icon's click, HIDE-06 included), Secondary Bar and Settings, with eight SF Symbols; slice 8 adds Focus Mode, and Quick Search follows (SPEC-FURL-2026-11-13-004): its widget opens or closes Quick Search as the shortcut does, and the log says when a widget closed it; a widget saved with an action this build does not know opens Settings.
  - Given a widget 'Quick Search' enabled, When it is clicked, Then Quick Search opens
  - Given a badge text of 20 characters, When saved, Then it is cut to 12 (neg)
  - Given a widget is disabled or deleted, When the layout syncs, Then its status item is removed (neg)
  - Draft: implemented (B16, not in the draft spec). Check: unit.
- **BAR-12** [SHOULD] WHEN the bar opens, NookBar slides it down 16 pt into place while fading it in over 0.24 s, and does so without motion when Reduce Motion is on. Slice 6: AppKit's animator at the display's refresh rate, ease-out.
  - Given Reduce Motion is off, When the bar opens, Then the animation lasts 0.24 s
  - Given Reduce Motion is on, When the bar opens, Then it appears at once (neg)
  - Draft: implemented (B9 slide; no FPS test). Check: smoke, unit.
- **BAR-13** [MUST] WHEN NookBar has posted a delegated click, NookBar keeps the zone revealed until the item's menu closes (kAXMenuClosedNotification, up to 8 s, then while another process shows a pop-up-level window, up to 60 s more) and then restores the previous zone; quitting, SIGTERM or a crash leaves every item shown. Slice 6 (D4): the signal is the window list, not `kAXMenuClosedNotification`, whose observer would have to live in NookBarScanner (ADR-FURL-2026-11-10-003); NookBar reads it every 200 ms, waits up to 8 s for a window at the pop-up menu level, then while one shows up to 60 s more, and takes the menu as closed after two reads without one; auto-collapse waits for the lease and the user's collapse ends it.
  - Given the menu closes after 3 s, When the notification arrives, Then the zone is restored
  - Given a popover that never reports closing and no pop-up window shows after 8 s, When the check runs, Then the zone is restored (neg)
  - Given the user quits NookBar during the wait, When NookBar exits, Then all items are shown (neg)
  - Given the 60 s limit is reached, Then the zone is restored
  - Draft: implemented (8 s, then 500 ms polling up to 60 s). Check: owner, unit. Gate: G4.
- **BAR-14** [SHOULD] WHEN the user clicks outside the bar, changes Space, a display changes or another app activates, NookBar closes the bar; WHEN Escape is pressed, NookBar closes it if Accessibility lets it see the key. Slice 6: the monitors watch the mouse only and ignore tagged events; Escape closes the bar only while NookBar is active, since NookBar watches no key globally (PERM-06).
  - Given the bar is open, When the user clicks elsewhere, Then it closes (mouse monitor needs no permission)
  - Given Accessibility is not granted and Safari is frontmost, When Escape is pressed, Then the bar stays open (neg, documented)
  - Given a display is unplugged, When screens change, Then the bar closes without a crash
  - Draft: implemented (mouse, Escape local and global; no Space or screen handling). Check: unit.
- **BAR-15** [SHOULD] WHEN a left click NookBar makes for the user finds the item in its last reading but cannot place it on screen (off the bar, under the front app's menus or under the notch), NookBar asks NookBarScanner to press it once with AXPress, with a 2 s messaging timeout, instead of reporting no room; every other outcome reports no room once, and NookBar never retries (ADR-FURL-2026-11-10-003). An item no reading holds is never pressed and ends with the not-shown notice (SPEC-FURL-2026-11-19-004), and a click NookBar may not post because its windows left the item's display ends with no room, never with a press. Slice 6 did not build it, and the owner moved it to slice 14 (2026-11-09); an item out of view is in no reading to press (finding 23).
  - Given a crowded bar with no room and Accessibility granted, When an item is clicked, Then AXPress is sent once
  - Given AXPress returns kAXErrorCannotComplete, When the call returns, Then one notice shows and there is no retry (neg)
  - Given no AX element is known for the item, Then no AX call is made and the no-room notice shows (neg)
  - Draft: missing (new). Check: owner, unit.
  - Slice 14 (SPEC-FURL-2026-11-10-005): the app names the one running process with the item's bundle identifier and waits 2.5 s for the answer; the press takes a click's last checks first (the lease held, NookBar not arranging), and NookBarScanner presses only within 400 ms of the request; it reads its own trust, matches the element by identifier, or by title and description, and answers `pressed`, `notFound`, `failed` with the AXError, `notTrusted` or `timedOut`; `pressed` keeps the zone shown and watches the menu as BAR-13 does. Two processes with the bundle, a right click (Q5), a zone that did not show in time and an item no reading has report no room with no press.
- **BAR-16** [MUST] NookBar gives each own status item (spacer, group, widget) an autosave name with a fixed prefix and an accessibility identifier, finds them by those and never by process, sets the autosave name to nil before removing a deleted item, and removes all of them on quit. The icon's identifier comes with slice 3, which reads it (HIDE-33). Slice 6: autosave names `NookBarSpacer-`, `NookBarGroup-` and `NookBarWidget-` with the item's UUID and a test copy's suffix, identifiers `com.lucasvu-labs.nookbar.<kind>.<uuid>`.
  - Given two group items and a third-party item, When a scan runs, Then NookBar's own items are excluded by prefix
  - Given a spacer is deleted, When it is removed, Then its saved position is cleared (autosaveName nil first)
  - Given NookBar quits, When the app exits, Then none of its items remain (neg)
  - Given an item with no known name, When identity is checked, Then it is never taken as NookBar's by its process (neg)
  - Draft: implemented (prefix list; accessibility identifier on dividers). Check: smoke, unit.
- **BAR-17** [MUST] WHEN the bar opens, NookBar places it on the display of the invoking status item, or the display under the pointer for a hotkey, clamped 8 pt inside that display's frame.
  - Given the click came from the built-in display's item, When the bar opens, Then its frame is inside that display
  - Given the anchor is 4 pt from the right edge, When the bar opens, Then it is moved left to keep an 8 pt margin
  - Given the invoking display is unplugged while open, When screens change, Then the bar closes (neg)
  - Draft: partial (master item's screen, else the first screen). Check: snapshot, unit.

### Quick Search and shortcuts (SEARCH)

A non-activating key panel finds any item by fuzzy search and clicks it; global shortcuts use Carbon hotkeys, which need no permission if G8 confirms it.

- **SEARCH-01** [MUST] WHEN the Quick Search shortcut (default ⌘⇧Space) is pressed, NookBar shows the Quick Search panel as the key window without activating NookBar and without any permission; pressing it again while the panel is open closes the panel.
  - Given NookBar runs with default bindings and no permission, When the quickSearch hotkey event arrives, Then the panel is visible and key and the frontmost app is unchanged.
  - Given the panel is open, When the shortcut arrives again, Then the panel closes and the next open starts with an empty query.
  - (neg) Given the user cleared the Quick Search shortcut, When ⌘⇧Space is pressed, Then NookBar's hotkey registry holds no registration for it and nothing opens.
  - (neg) Given another app holds the same combination, When NookBar registers, Then registration still succeeds and no warning is shown, because Carbon allows shared non-exclusive registrations.
  - Draft: implemented (default ⌘⇧Space, Carbon, NSApp.activate then restore). Check: smoke, snapshot, unit. Gate: G8. Slice 7: smoke checks the frontmost app, not `NSApp.isActive` (finding 29).
- **SEARCH-02** [MUST] WHEN the user types in Quick Search, NookBar ranks menu bar items by fuzzy match of the query against every name field of the item (AX description, AX title, window name, app name), ignoring case, diacritics (đ counts as d) and width variants, and shows all items in menu bar order when the query is empty.
  - Given an item named "Dịch", When the query is "dich", Then it is listed.
  - Given an item "Wi‑Fi" (non-breaking hyphen), When the query is "wifi", Then it is listed.
  - Given an item with AX title "Mute" of the app "Zoom", When the query is "zoom", Then it is listed (the draft ranked only the merged title).
  - (neg) Given items "Wi-Fi" and "Battery", When the query is "xyz", Then the list is empty and the empty-state text shows.
  - (neg) Given an item "Bluetooth Audio", When the query is "ab", Then it is not listed: no b follows an a (the draft's "ba" does match it).
  - Draft: implemented (FuzzySearch subsequence scoring, but QuickSearchModel ranks only MenuBarItem.title). Check: unit. Gate: G3.
- **SEARCH-03** [MUST] WHILE Quick Search is open, NookBar moves the selection with the Up and Down arrows (wrapping), clicks the selected item with Return, right-clicks it with ⌥Return, and closes with Escape; keys pressed during IME composition belong to the input method.
  - Given three results and the second selected, When Down is pressed, Then the third is selected; at the last row Down selects the first.
  - Given a selected item, When Return is pressed, Then the panel closes and a left click on that item is requested through the click port.
  - Given a selected item, When ⌥Return is pressed, Then a right click is requested.
  - (neg) Given zero results, When Return is pressed, Then nothing is clicked and the panel stays open.
  - (neg) Given Vietnamese Telex composition is in progress (marked text), When Return is pressed, Then the composition is committed and no item is clicked.
  - Draft: implemented (SwiftUI onKeyPress, untested). Check: smoke, unit.
- **SEARCH-04** [MUST] NookBar shows each Quick Search row with the item's icon, name, current zone and own shortcut (if any), using the app icon when Screen Recording is not granted, and shows no zone and no shortcut control when it cannot know them.
  - Given an item in the hidden zone with the shortcut ⌃⌥M, Then its row shows the icon, name, "Hidden" and ⌃⌥M.
  - Given Screen Recording is not granted, Then the icon is the owning app's icon (NSRunningApplication.icon).
  - (neg) Given the layout is unsettled, Then the rows show no zone; Given an item known only by position (ADR-FURL-2026-11-06-001) or a system item, Then it has no row and no shortcut (slice 7).
  - (neg) Given Accessibility is not granted, Then Quick Search shows a notice with a button that opens the Accessibility prompt, and Return clicks nothing.
  - Draft: implemented (untested UI). Check: owner, snapshot.
- **SEARCH-05** [MUST] WHEN the user records a shortcut in Settings › Shortcuts for toggling the hidden zone, the secondary bar, Quick Search, NookBar's own icon or Focus Mode, NookBar stores the key code and modifiers, suspends all global shortcuts while recording, and refuses combinations that cannot work.
  - Given recording is on, When the user presses ⌃⌥H, Then the binding is saved, shown as ⌃⌥H, and registered.
  - Given recording is on, When Escape is pressed, Then recording ends and the old binding stays; When Delete is pressed, Then the binding is cleared.
  - Given recording is on and Quick Search is bound to ⌘⇧Space, When the user presses ⌘⇧Space, Then the recorder receives it and Quick Search does not open.
  - (neg) Given the user presses ⌥⇧K only (no ⌘ or ⌃), Then the recorder refuses it with a message (Option-only registration failed with -9868 on macOS 15 by design).
  - (neg) Given the combination is already bound to another action, Then the recorder refuses it and names the other action, and the other binding is kept (the draft silently removed it).
  - (neg) Given the user presses a reserved combination such as ⌘Q, Then it is refused.
  - Draft: implemented (HotKeyRecorder with NSEvent local monitor; refused keys; Escape cancels, Delete clears). Check: unit. Gate: G8. Slice 7: ⌘ as the only modifier is refused, and so are ten reserved combinations: ⌘⇧3, ⌘⇧4, ⌘⇧5, ⌘⇧Q, ⌃⌘Q, ⌃⌘F, ⌥⌘Esc, ⌃Space, ⌃⌥Space and ⌃⌘Space; slice 8 adds Focus Mode's shortcut as the sixth action.
- **SEARCH-06** [MUST] NookBar lets the user assign one own shortcut to each menu bar item that has a stable ID; WHEN it is pressed, NookBar clicks that item through the same path as Quick Search.
  - Given an item with the stable ID com.vendor.app/Name and shortcut ⌃⌥1, When ⌃⌥1 is pressed, Then a left click for that ID is requested through the click port.
  - Given the item's app is not running, Then the binding stays in the list marked unavailable and its press does nothing.
  - (neg) Given an item whose ID is positional (bundle/#3), Then Settings offers no shortcut control for it.
  - (neg) Given Accessibility is not granted, When the shortcut is pressed, Then no click is attempted and Settings › Permissions opens.
  - Draft: implemented (HotKeyAction.clickItem(itemID), no item-key test). Check: owner, unit. Gate: G8.
- **SEARCH-07** [MUST] WHEN the user presses the Navigate the Menu Bar shortcut, NookBar opens Quick Search's panel in navigation mode: its rows are the items Quick Search lists, in their order on the bar (left to right, the hidden zones in their places), the first highlighted; Left and Right, and Up and Down, move the highlight, wrapping; typing keeps the rows whose names hold the text, still in bar order; Return closes the panel and clicks the item, ⌥Return right-clicks, Escape closes; NookBar's panel and key focus are gone before the click, so the opened menu runs on the owning app's own key handling.
  - Given five items and the third highlighted, When Right is pressed, Then the fourth is highlighted; Given the fifth, When Right is pressed, Then the first.
  - Given Slack, Dropbox and Docker in that order, When "sl" is typed, Then Slack remains; When it is cleared and "o" is typed, Then Dropbox and Docker remain, in bar order.
  - Given a highlighted item, When Return is pressed, Then the navigation panel closes and one click is requested for that item.
  - Given a highlighted item in the hidden zone, When Return is pressed, Then the click path reveals the zone as BAR-03 does.
  - (neg) Given no navigation shortcut is bound, Then the mode cannot open (no default binding is registered).
  - (neg) Given Accessibility is not granted, When Return is pressed, Then no click is attempted and the permission notice shows.
  - Draft: partial (spec section 7 records the deviation: only Quick Search and per-item shortcuts). Check: owner, smoke.
  - Slice 14 (Q7 of SPEC-FURL-2026-11-10-005): the mode is Quick Search's panel over the items it lists, not a strip of its own with Apple's items; Navigate the Menu Bar is the seventh action of Settings › Shortcuts, with no keys by default.
- **SEARCH-08** [MUST] WHEN a global shortcut is pressed, NookBar completes the shortcut's action within 40 ms at the 95th percentile, measured in process from the hotkey event's time stamp to the action having taken effect, and records the measurement as signposts and one log summary.
  - Given 30 synthetic kEventHotKeyPressed events for Quick Search, Then the logged p95 of event-to-panel-shown is at most 40 ms.
  - Given a hotkey that toggles the hidden zone, Then event-to-status-item-length-applied is measured the same way.
  - (neg) Given a stub action that takes 60 ms, Then the latency check fails (the check must be seen failing before the budget is trusted).
  - (neg) Given no event arrives, Then no latency line is logged and the check reports no data rather than pass.
  - Draft: partial (Carbon registration only; spec marks it passed with no measurement; 40 ms in the matrix, 42 ms in the budget table). Check: smoke, unit. Gate: G8. Slice 7: `make smoke` sends a Debug copy 30 synthetic events each for Quick Search and for Hidden, to its own event target; the effect ends at the panel ordered in, or at the zones' first length (finding 30); p95 26.7 ms and 4.2 ms on 2026-11-09.
- **SEARCH-09** [MUST] NookBar lets the user assign a shortcut to each profile, keyed by the profile's ID, and WHEN it is pressed, NookBar switches to that profile through the same path as the menu.
  - Given profile "Work" bound to ⌃⌥W, When ⌃⌥W is pressed, Then the switch to Work is requested.
  - Given the profile is renamed, Then the binding still works and shows the new name.
  - (neg) Given the profile is deleted, Then its binding is removed and no failure warning is shown.
  - (neg) Given the shortcut is bound to profile A, When the user records the same keys for profile B, Then it is refused as a duplicate.
  - Draft: implemented (HotKeyAction.switchProfile(profileID), one test). Check: unit. Moved to slice 8, with the profiles it switches (Q2 of SPEC-FURL-2026-11-09-008). Slice 8: `shortcuts.profiles` in `settings.json`, by ID, in a Profiles section of Settings › Shortcuts; of two equal shortcuts the six actions come first, then profiles, then items; a refused press opens Settings › Profiles; a shortcut whose profile is gone is dropped at launch, unless `profiles.json` could not be read.
- **SEARCH-10** [MUST] WHEN registering a shortcut fails, NookBar keeps running, shows the shortcut in Settings › Shortcuts with the reason (duplicate in NookBar, refused by macOS with the status code, or the same keys as an enabled macOS shortcut), and retries at launch and whenever the bindings change.
  - Given two stored bindings with the same keys, Then the second is flagged duplicate and the first works.
  - Given the real Carbon adapter and the same combination registered twice in one process, Then the second call returns eventHotKeyExistsErr and the binding is listed as failed.
  - Given the keys equal an enabled entry of CopySymbolicHotKeys, Then Settings shows an advisory that the system shortcut may take precedence.
  - (neg) Given a combination held only by another app's non-exclusive registration, Then no warning is shown (Carbon cannot reveal it).
  - (neg) Given one binding fails, Then the other bindings still register.
  - Draft: implemented (failedHotKeys; message "taken by another app"; fake registrar always returned true). Check: unit.
- **SEARCH-11** [MUST] NookBar never writes the Quick Search query, item titles or shortcut combinations of items to the log, and drops the query when the panel closes.
  - Given the user types "bank" and opens an item, Then the unified log holds no line containing "bank" or the item's title.
  - Given the panel is closed and reopened, Then the query field is empty.
  - (neg) Given a registration failure, Then the log line carries the status code and the action name, not the item title.
  - (neg) Given latency measurement, Then the log line carries durations only.
  - Draft: new (the draft logged item titles in places; AGENTS.md forbids personal data in logs). Check: smoke.

### Rules (RULE)

A pure rule engine in NookBarCore reveals or hides items on app, power, Wi-Fi, Bluetooth, time, shell and icon events, merges reveal requests through leases, and logs what fired without item titles.

- **RULE-01** [MUST] NookBar learns of app, power, Wi-Fi, Bluetooth and clock changes from system notifications and one-shot timers, never from a repeating poll, and starts a repeating check (script, icon) only while an enabled rule of that kind exists and its permission and approval hold.
  - Given only app, power, Wi-Fi, Bluetooth and time-window rules, When the Mac is idle for 60 s, Then NookBar's average CPU stays within PERF-02's budget and it owns no repeating timer.
  - Given no enabled script rule, When Settings is closed, Then no script runner is scheduled.
  - (neg) Given an enabled script rule whose command is not approved, When the sources start, Then no timer for it is armed and no process starts.
  - (neg) Given a time-window rule is turned off, When its boundary passes, Then no timer fires for it.
  - Draft: partial: events are notification-driven, but script (60 s to 24 h), icon (10 to 600 s) and time-window timers poll; spec section 6 marks 0.0% as passed with no measurement. Check: measure, smoke, unit.
  - Slice 9 (SPEC-FURL-2026-11-09-013, R9): the threshold is PERF-02's budget, measured by `make measure` with an app rule, a battery rule and a time window in its data folder. Each source runs only while an enabled rule needs it: apps (key-value observing and the activation notification), power (the power source notification), Wi-Fi only with Location granted, Bluetooth only with Bluetooth allowed, the clock (wake, clock, time zone and day notifications plus one one-shot timer to the next window start), and a shell check per approved enabled rule, re-armed once after each check. A source that stops takes a new baseline when it starts again.
- **RULE-02** [MUST] WHEN an app with a matching bundle identifier launches, quits or becomes frontmost, NookBar fires the rules that watch that event once.
  - Given a rule 'when com.apple.finder activates', When Finder comes to the front, Then the rule fires once.
  - Given the same rule, When Finder is already frontmost and the user clicks inside it, Then the rule does not fire again.
  - (neg) Given a rule on an app's quit, When another app quits, Then nothing fires.
  - (neg) Given the rule is disabled, When the app launches, Then nothing fires and nothing is logged.
  - Draft: implemented (SystemRuleEvents + RuleEvaluator, tests). Check: smoke, unit.
  - Slice 9: apps already running and the app in front when the source starts are a baseline and fire nothing.
- **RULE-03** [MUST] WHEN the internal battery level falls from at or above a threshold to below it, or the power adapter connects or disconnects, NookBar fires the matching rules once per change.
  - Given a rule 'battery below 20', When the level goes 21 then 19, Then it fires once; When it then goes 18, Then it does not fire again.
  - Given a rule 'adapter connected', When the adapter is plugged in, Then it fires once.
  - (neg) Given a desktop Mac with no battery, When a battery rule exists, Then the rule never fires and the editor says this Mac has no battery.
  - (neg) Given a battery rule and a level already below 20 at launch, When NookBar starts, Then it does not fire until the level reaches 20 or more and falls again.
  - Draft: implemented (IOPS, tests); threshold 5 to 95. Check: unit.
  - Slice 9: the first reading of the power source is a baseline; a Mac without an internal battery logs nothing for a battery rule.
- **RULE-04** [MUST] WHEN the Wi-Fi interface joins a network whose name equals a rule's network name, NookBar fires the rule once; WHILE Location access is not granted, NookBar shows the rule as 'Needs Location access' and does not fire it.
  - Given a rule 'joins Office' and Location granted, When the Mac joins Office, Then it fires once.
  - Given the Mac stays on Office, When it roams between access points, Then the rule does not fire again.
  - (neg) Given Location not granted, When the Mac joins Office, Then the rule does not fire, the pane shows 'Needs Location access' and no Location prompt appears by itself.
  - (neg) Given Location not granted, When Wi-Fi turns off, Then NookBar does not treat the missing name as 'left the network'.
  - Draft: implemented, needs Location; no gate before use (SSID is nil without it). Check: owner, snapshot, unit.
  - Slice 9 (Q3, Q4): the source runs only while Location is granted; its first reading is a baseline, so being on the network when Location is granted fires nothing; a name lost and back within 10 s is roaming.
- **RULE-05** [MUST] WHEN a Bluetooth device whose name contains a rule's text (ignoring case) connects, NookBar fires the rule once; devices already connected when NookBar starts do not fire it.
  - Given a rule 'AirPods', When 'Anh's AirPods Pro' connects, Then it fires once.
  - Given the AirPods were already connected at launch, When NookBar starts, Then nothing fires.
  - (neg) Given the Bluetooth permission is denied, When a device connects, Then the rule does not fire and the pane shows 'Needs Bluetooth access'.
  - (neg) Given the rule text is empty, When the editor saves, Then it refuses unless 'Any device' is chosen.
  - Draft: implemented (IOBluetoothDevice.register, test); watched only while a rule needs it. Check: owner, snapshot, unit.
  - Slice 9: devices are told apart by address; the text matches ignoring case only (Q7); the source starts only while Bluetooth is allowed, so no IOBluetooth call can raise its prompt.
- **RULE-06** [MUST] WHEN a rule's daily time window starts, NookBar fires the rule once, honouring its weekdays and windows that run past midnight, and re-arms its one-shot timer after wake, a clock change, a time-zone change or a day change.
  - Given 09:00 to 17:00 on weekdays, When it becomes 09:00 on Monday, Then the rule fires once.
  - Given 22:00 to 02:00 on Friday, When it is 01:00 on Saturday, Then the Friday window still applies.
  - Given the Mac slept through 09:00 and wakes at 09:30, When the wake notification arrives, Then the rule fires once because the window now holds.
  - (neg) Given a Monday-only window, When it is 10:00 on Tuesday, Then nothing fires.
  - (neg) Given the user changes the time zone, When the notification arrives, Then NookBar recomputes the boundary and does not fire twice for one window.
  - Draft: implemented (TimeWindow, tests); Task.sleep chain. Check: unit.
  - Slice 9 (Q2): a window that holds at launch or wake and has not fired for that occurrence fires once; an occurrence is the calendar day it starts on, kept in memory only.
- **RULE-07** [MUST] WHEN a rule's approved shell command exits with status 0 after not having succeeded, NookBar fires the rule once; the command is re-checked at the rule's interval (1 minute to 24 hours) while the rule is enabled.
  - Given an approved command 'pgrep -x Slack' every 5 minutes, When Slack starts and the next check exits 0, Then the rule fires once.
  - Given the command keeps exiting 0, When the next checks run, Then the rule does not fire again.
  - (neg) Given a command that exits 1, times out after 10 s or is not found, When checked, Then the result is false and nothing fires.
  - (neg) Given a command that is not approved, When the interval elapses, Then it does not run.
  - Draft: implemented for shell (ShellScriptRunner, CommandApprovals, tests). Check: smoke, unit.
  - Slice 9 (Q3): the first check runs at once when the rule becomes enabled and approved, and a first check that exits 0 fires.
- **RULE-08** [SHOULD] WHEN the picture of a watched item differs from its previous picture by more than 12 bits of a 64-bit hash, NookBar fires the rule once; the check runs only when 'Check icon changes' is on, Screen Recording is granted and the item's identity is stable.
  - Given a watched item and the check on, When its icon gains a red badge (more than 12 bits), Then the rule fires once.
  - Given the menu bar tint flips between light and dark, When the glyph is unchanged, Then the rule does not fire (the hash is compared with its complement too).
  - (neg) Given Screen Recording is not granted, When the interval elapses, Then no capture is attempted, no prompt appears and the rule shows 'Needs Screen Recording'.
  - (neg) Given the item is known only by position (ADR-FURL-2026-11-06-001), When the rule is evaluated, Then it waits and no picture is compared.
  - Draft: implemented as an 8x8 average hash, polled every 10 to 600 s, off by default. Check: measure, owner, snapshot, unit. Gate: G7.
  - Slice 14 (SPEC-FURL-2026-11-10-005): each check reads the switch and, while the main menu bar is on screen, the bar through NookBarScanner, and captures only an item wholly on a display's bar, right of the front app's menus and clear of the notch as a delegated click finds them (SPEC-FURL-2026-11-19-004), through ScreenCaptureKit without NookBar's windows, as 8 × 8 grey levels; the rule fires when the new hash is more than 12 bits from the previous one and from its complement, and the first capture only records it. 'Check Icon Changes' is one switch for every icon rule, shown in the icon rule's editor (Q6); an item in a collapsed zone keeps its previous hash.
- **RULE-09** [MUST] WHEN several rules ask to show the same item or zone, NookBar merges the requests into one lease that ends at the latest end time, and returns the item or zone to its place only when that last lease ends.
  - Given rule A shows Item X for 10 s at t=0 and rule B shows it for 30 s at t=5, When t=10, Then X stays shown; When t=35, Then X goes back.
  - Given a time-window rule with no length, When it fires, Then the lease lasts until the window ends.
  - (neg) Given the user moves X by hand while leased, When the lease ends, Then NookBar does not move X back.
  - (neg) Given NookBar quits, gets SIGTERM or crashes with leases active, When it next starts, Then no lease exists and every item is shown (no lease is stored).
  - (neg) Given a lease for an item that disappears from the bar, When the next scan runs, Then the lease is dropped.
  - Draft: implemented (RevealLeases, tests); without Accessibility the zone opens instead. Check: smoke, unit. Gate: G1, G2.
  - Slice 9 (Q1, Q15): showing an item holds the zone the last full reading placed it in; nothing is dragged. A hold ends at its time, when the user collapses the zones, when a full reading does not find its item, or when NookBar quits; a change to a rule ends no hold. Holds are kept apart from a delegated click's lease.
  - Parity Slice 3 (`SPEC-FURL-2026-11-18-003`, `ADR-FURL-2026-11-18-003`): `Rule.revertsWhenEnded` holds zones/items per `rule.id` at `.distantFuture` (`RuleOutcome.heldZone`/`heldItem`) or remembers the previous active profile and reverts with `.revertedProfile` when `RuleEngine.step` reports `Transition.ended` (or when the rule is disabled, edited, or deleted); five new triggers (`wifiDisconnected`, `wifiNotMatching`, `bluetoothDisconnected`, `displayConnected`, `systemAppearance`), `SecondaryBarController.openForRuleOverflow` (`HIDE-06`), `Test Rule` / `Clear` log / `Choose App…` / `Use Current Wi-Fi`, `QuickSearchPanel` `NSGlassEffectView`, `ProfilesController.duplicate`, and sanitized `NookBarBackup` (`<= 2 MB`, stripping HMAC approvals) complete public-API menu bar manager parity.
- **RULE-10** [MUST] NookBar records every rule outcome (fired with action kind and duration; skipped because not approved, needs a permission or identity unstable; failed) in a log shown in Settings, newest first, as structured entries rendered in the current interface language, without item titles, network names, device names or command text.
  - Given a rule fires, When the user opens Settings > Rules, Then the log shows its date, the rule's name and 'Showed an item for 10 s'.
  - Given the language is switched to Vietnamese, When Settings reopens, Then old entries show in Vietnamese.
  - Given 201 entries, When the next is added, Then only the newest 200 remain and entries older than 30 days are dropped.
  - (neg) Given a Wi-Fi rule for 'Home-5G' fires, When the log file is read, Then it contains no SSID.
  - (neg) Given a reveal-item rule fires, When the log file is read, Then it contains no item title.
  - (neg) Given Copy Diagnostics is used, When its text is produced, Then it contains no log entries.
  - Draft: implemented (RuleLogEntry, rule-log.json, cap 200); detail strings stored localized and with item titles. Check: snapshot, unit.
  - Slice 9 (Q6): an entry holds the date (ISO 8601), the rule's ID and the outcome's tokens; Settings shows the rule's name as it is now, or "A deleted rule".
- **RULE-11** [MUST] NookBar runs a rule's shell command or AppleScript only when its approval is the HMAC-SHA256 of the exact text under the key in NookBar's login-keychain item, and creates the key only when the user approves a command, never when it checks one.
  - Given the user types a command in the editor and presses Save, When the keychain allows, Then the rule stores the approval and runs.
  - Given a command changed in rules.json by another program, When NookBar starts, Then the rule shows 'Not approved', logs it once and runs nothing until Approve shows the whole command.
  - (neg) Given the on/off toggle, When it is switched, Then no approval is made.
  - (neg) Given a rename of a rule whose command another program wrote, When Save is pressed, Then the command stays not approved.
  - (neg) Given a command with a control, format, separator, private-use or unassigned character, or over 2,000 characters, When approval is attempted, Then it is refused in the editor and the sheet.
  - (neg) Given no key exists, When a check runs, Then no key is created.
  - Draft: implemented (CommandApprovals, KeychainApprovalKeyStore, ScriptCheck.canApprove, tests). Check: smoke, snapshot, unit.
  - Slice 9: the signed message is `com.lucasvu-labs.nookbar.script-rule.v1`, a line feed and the command; the key is the generic password of service `com.lucasvu-labs.nookbar`, account `script-rule-approval-key`; tests use a key store in memory.
- **RULE-12** [MUST] NookBar runs an approved command as /bin/zsh -f -c with PATH=/usr/bin:/bin:/usr/sbin:/sbin, HOME, USER and LOGNAME from the user database and LANG=en_US.UTF-8, in the home folder, with no input or output, and ends it after 10 s; exit 0 is true and everything else is false.
  - Given 'test -d "$HOME"', When run, Then it exits 0 and counts as true.
  - Given a planted ~/.zshenv that creates a file, When a command runs, Then the file is not created.
  - (neg) Given 'sleep 30', When 10 s pass, Then the command is ended and counts as false.
  - (neg) Given a command that ignores the first termination signal, When the limit passes, Then NookBar kills its process group so no child outlives the check.
  - (neg) Given NookBar's own environment holds a variable, When the command prints its environment, Then the variable is absent.
  - Draft: implemented (ShellScriptRunner; 10 s; tests). Check: smoke, unit.
  - Slice 9 (Q14): `posix_spawn` with a process group of its own, every signal at its default and none blocked, standard input and output on `/dev/null`; SIGTERM to the group after 10 s, SIGKILL 1 s later, SIGKILL to what is left once the leader ends and to every group as NookBar quits. Tests run no shell: the real runs are owner-watched.
- **RULE-13** [SHOULD] NookBar's Rules pane offers a button that opens System Settings at Focus and a list of its automation URLs, each with Copy and Run, built from the same command type that parses them.
  - Given the Rules pane, When the user presses 'Open Focus Settings', Then System Settings opens at Focus (extension com.apple.Focus-Settings.extension).
  - Given 'nookbar://toggle', When Copy is pressed, Then the pasteboard holds exactly that text and the button says 'Copied' for 2 s.
  - Given any listed URL, When parsed by the command parser, Then it yields the command it is listed for.
  - (neg) Given no handler opens the Focus URL, When the button is pressed, Then NookBar shows a note and does not crash.
  - (neg) Given the interface is Vietnamese, When the pane shows, Then every title and caption is a reviewed Vietnamese string (the draft used verbatim English).
  - Draft: implemented (AutomationURLsSection), strings hard-coded in English. Check: snapshot.
  - Slice 9 (Q8): the links are toggle, toggle Always hidden, show Hidden for 10 s, hide, bar, search, Settings › Rules, Focus Mode and one per profile by ID; Run runs the command through the paths the icon, the shortcuts and the profiles take, until slice 12 registers the URL scheme.
- **RULE-14** [SHOULD] WHEN a rule's approved one-line AppleScript, for the one app the rule names, returns a value other than false or a non-zero integer after a check that did not, NookBar fires the rule once. A check runs only while that app is running and allows Automation (PERM-07), as `/bin/zsh -f -c` that execs `/usr/bin/osascript` with NookBar's fixed wrapper and the app and the script as its arguments, under the shell commands' environment, interval and 10 s limit; a script that returns no value counts as false.
  - Given an approved script asking Music whether it is playing, Music running and Automation for Music allowed, When Music plays, Then the rule fires once.
  - Given the approved script 'return 0', When checked, Then it counts as true; 'return false' and 'return 1' count as false.
  - (neg) Given Automation for the app is not asked yet or denied, When the check comes, Then nothing runs, the rule reads 'Needs Automation access' with Allow…, and the log says 'skipped: needs-automation' once a launch.
  - (neg) Given the app is not running, When the check comes, Then nothing runs and nothing is asked.
  - (neg) Given an approval signed for a shell command with identical text, or for the same script with another app, When checked for this rule, Then it does not verify (the signed message holds the language and the app).
  - Draft: missing (matrix line only; the draft has no AppleScript condition). Check: owner, snapshot, unit.
  - Built after slice 14 (SPEC-FURL-2026-11-10-006, ADR-FURL-2026-11-10-004), as the owner chose on 2026-11-10: the script is approved as a command is (ADR-FURL-2026-10-22-006), so a change of the app alone waits for Approve…; the result is read from the wrapper's exit status only. A script that sends events to another app can still make macOS ask for that app during a check, and scripting additions the user installed load into `osascript`: the two risks the owner accepted. The real prompt and a real rule are the owner's check.
- **RULE-15** [MUST] WHILE an item's identity is known only by position, NookBar leaves rules that name that item (reveal item, icon changed) pending, shows 'Waiting for a stable item name', and performs no move or capture for them.
  - Given macOS 26 without Accessibility so Control Center items have only positions, When a reveal-item rule's condition is met, Then nothing moves and the log says 'Skipped: item identity not stable'.
  - Given Accessibility is granted and the item gets a stable name, When the condition is met again, Then the rule fires.
  - (neg) Given a rule that opens a zone, When identity is unstable, Then it still fires (zones do not depend on item identity).
  - Draft: missing (rules never checked identitiesAreStable). Check: snapshot, unit.
  - Slice 9: an item waits for a stable name when NookBar has no full reading, or the last one lacks its key but has an item known only by its position with the key's bundle or none; otherwise a missing item fails as not found.
- **RULE-16** [MUST] NookBar never asks for a permission by itself for a rule; each rule source with a missing permission (Location, Bluetooth, Screen Recording, Automation, Keychain) shows its state and a button that asks, and works as soon as the state turns granted. An AppleScript rule's script can still make macOS ask for an app other than the one the rule names: the risk the owner accepted for RULE-14 (ADR-FURL-2026-11-10-004).
  - Given an AppleScript rule whose app denied Automation, When the user allows it in System Settings and comes back to NookBar, Then the rule checks at once.
  - Given a Wi-Fi rule is saved without Location, When the pane shows, Then it reads 'Needs Location access' with a Grant button and no system prompt appeared.
  - Given the user grants Location, When the authorization change arrives, Then the source restarts and the rule is active without a relaunch.
  - (neg) Given Screen Recording is off, When an icon rule is saved, Then no capture starts and no prompt appears.
  - (neg) Given Accessibility is not granted, When rules need no Accessibility, Then rules behave normally.
  - Draft: partial (permissions UI exists; no per-rule state). Check: owner, snapshot.
  - Slice 9: Grant… asks while macOS answers Not determined and opens System Settings after that; Location's change arrives through its manager's delegate, Bluetooth's through the central manager made on the press, and both on activation.
- **RULE-17** [MUST] NookBarCore reads a rules document, in the shape `rules.json` keeps, with every value clamped to the editor's limits, loads at most the first 200 readable rules, and reports the rules it did not load: unknown or incomplete ones, and those past the limit.
  - Given a rules document with an interval of 5 s, When read, Then the interval is 60 s.
  - (neg) Given a document with 10,000 rules, When read, Then only the first 200 load and the rest are reported.
  - Draft: partial (JSONFile, quarantine, clamps). Slice 1 split the file into RULE-18 (2026-11-06). Check: unit.
- **RULE-18** [MUST] NookBar stores rules in rules.json through the store (written atomically with owner-only permissions; an unreadable file is moved aside as <name>.unreadable-<stamp>.json), starts with no rule running when the file is unreadable, and treats an approval that does not match its command as Not approved.
  - Given a corrupt rules.json, When NookBar starts, Then it is renamed aside and the Rules pane is empty with a note.
  - (neg) Given rules.json holds an approval for a command it does not match, When read, Then the rule is Not approved.
  - Draft: split from RULE-17 (slice 1, 2026-11-06); 0600 permissions claimed in tracking but not written. Check: unit.
  - Slice 9 (R1.f): rules NookBar cannot load are kept as written and written back after the others, and Settings says how many.

### Profiles, Focus Mode and Clean Setup (PROF, HIDE-14, HIDE-15)

A profile is a named arrangement of item identities across the three zones, never of positions. Focus Mode and Clean Setup are profile operations; macOS Focus can switch profiles through a Focus filter.

- **HIDE-14** [MUST] WHEN the user turns on Focus Mode, NookBar keeps visible only the items on the allowlist (and fixed items), moves the others to Hidden, saves nothing while it is on, and WHEN it is turned off NookBar re-applies the active profile.
  - Given allowlist {a} and visible a, b, clock, When Focus Mode turns on, Then b is in Hidden, a and clock stay visible, and profiles.json is unchanged.
  - Given NookBar quits while Focus Mode is on, When it restarts, Then recording is paused (HIDE-22) and Restore re-applies the profile.
  - (neg) Given an allowlist key whose app is not running, When Focus Mode turns on, Then it is ignored without error.
  - (neg) Given no Accessibility, When Focus Mode is toggled, Then the PROF-09 notice appears and nothing changes.
  - Draft: implemented (toggleFocusMode, Profiles.focusArrangement; tests); allowlist is one global setting, restore target kept in memory. Check: snapshot. Gate: G2. Slice 8 (SPEC-FURL-2026-11-09-010): the target is the profile in use with every present key placed as a switch places it, its Visible keys off the list moved first into Hidden; the list belongs to each profile and is empty by default; the mode is `profiles.mode` in `settings.json` beside `layoutUnsettled`, so after a restart Focus Mode is still on until Turn Off; one mode at a time, the new one replacing the other; while a mode is on, Settings' drops, group moves and Keep This Layout are refused and Restore acts as Turn Off; its shortcut is the sixth action of Settings › Shortcuts. Turn Off or Done that comes while the mode's start still waits behind another run drops that start, with no Restore and no drag (SPEC-FURL-2026-11-13-004).
- **HIDE-15** [MUST] WHEN the user chooses Clean Setup, NookBar remembers the active profile, then makes every movable item hidden in the always-hidden zone and keeps fixed items visible; Done returns to the remembered profile.
  - Given visible a, b, clock, When Clean Setup runs, Then a and b are always-hidden and clock is visible.
  - Given a user profile named "Clean Setup", When Clean Setup runs, Then that profile is untouched.
  - (neg) Given no Accessibility or unstable identities, When Clean Setup runs, Then the PROF-09 notice appears and nothing moves.
  - (neg) Given a user drag during Clean Setup, When scanned, Then it is not recorded.
  - Draft: implemented (Profiles.cleanSetup; tests); it replaces any profile with the same name and is then recorded like any profile. Check: snapshot, unit. Gate: G2. Slice 8: Clean Setup is no profile and writes none; it is `profiles.mode` `clean-setup` with `layoutUnsettled`, from Settings › Profiles or the icon's menu, and Done (End Clean Setup in the menu) applies the profile in use again.
- **PROF-01** [MUST] NookBar stores up to 50 named profiles, each holding an id, a name of 1 to 64 characters, an SF Symbol from an allow-list, a lock flag, a schema version, and the arrangement as three ordered lists (visible, hidden, alwaysHidden) of ItemKey values, where an ItemKey is HIDE-18's stable key (the bundle of the app that lists the item, with its identifier, description or title as HIDE-18 orders them), and is never a position. WHEN the menu bar is first read with stable identities and no profile exists, NookBar creates the profile "Everyday" from it. Slice 5 creates it from the first reading HIDE-19 records, as the saved layout, with the profile's `id`, `name`, `arrangement` and `unplaced`; slice 8 adds the rest.
  - Given three items with stable keys, When the first scan completes, Then profiles.json holds one profile "Everyday" whose lists contain exactly those keys in left-to-right order.
  - Given a profile saved while Mail was not running, When it is read back, Then Mail's key is still in its zone list (absent items are kept at the end of their zone).
  - (neg) Given one item known only by position, When the first scan completes, Then no profile is written and the Profiles pane explains why.
  - (neg) Given 50 profiles, When the user saves another, Then it is refused with a message and profiles.json is unchanged.
  - (neg) Given a name of 65 characters or only spaces, When saving, Then it is refused.
  - Draft: implemented (Core/Profiles.swift, tests); draft ID has a "#position" fallback and keys on the item title, which can change. Check: smoke, snapshot, unit. Gate: G3. Slice 8 adds the rest: Settings › Profiles with New Profile (the bar read with every zone shown becomes a profile in use, no drag), Rename, Symbol (20 SF Symbols, `menubar.rectangle` first; one outside the list reads as it), Lock, and Delete after a question (never the profile in use); names are 1 to 64 characters, trimmed, without control characters, and need not differ; the schema version is the file's, not one per profile; a profile is in use only while `activeProfile` names it, and while none is, the first recorded reading adds Everyday beside the others, unless 50 exist.
- **PROF-02** [MUST] WHEN the user, a Shortcut, AppleScript, a URL or a hotkey asks for a profile, NookBar makes that profile the requested one and updates its own state (active profile, Quick Search zone labels, secondary bar contents) within 100 ms on the test fakes, then moves the real items as PROF-07 says.
  - Given a fake mover that takes 0 ms and 40 items, When switchProfile runs, Then the model shows the new requested profile and the move plan within 100 ms by ContinuousClock.
  - Given the same call with a mover that takes 300 ms per move, When it runs, Then the requested profile shows within 100 ms and the state reads applying until the moves finish.
  - (neg) Given a profile ID that does not exist, When switching, Then nothing changes and no move starts.
  - (neg) Given a switch already running, When a second is requested, Then it is queued or refused and two move runs never overlap.
  - Draft: partial: draft states 100 ms but moves one item at a time (about 0.3 s each, its own spec section 7 says this is unmet by design). Check: measure, unit. Gate: G1, G2. Slice 8: the state shown within 100 ms is the requested profile (in Settings and the icon's menu) and the move plan; Quick Search's zones and the secondary bar keep showing where the items are, from each run's last reading, since a click goes where the item is (ADR-FURL-2026-11-19-002); the requests come from Settings, the icon's menu, a profile's shortcut and the Focus filter, and from Shortcuts, AppleScript and links with slice 12; a newer request replaces one still waiting; the log gives each switch's duration (the physical switch), measured by the owner's run.
- **PROF-03** [MUST] WHEN macOS turns a Focus on that has the NookBar filter, NookBar requests the filter's profile and remembers the previously active profile; WHEN that Focus turns off, NookBar requests the remembered profile.
  - Given a Focus filter set to "Presenting" and "Everyday" active, When the Focus turns on, Then "Presenting" is requested and "Everyday" is stored as the one to return to.
  - Given Focus A then Focus B without a gap, When B's filter arrives, Then the return profile is still "Everyday".
  - Given NookBar launches while a Focus with the filter is already on, When it starts, Then it reads FocusFilter.current and applies the profile.
  - (neg) Given the filter's profile was deleted, When perform runs, Then nothing moves and the filter reports not found.
  - (neg) Given Accessibility is missing, When perform runs, Then the PROF-09 notice is shown and no state changes.
  - Draft: implemented, untested (App/NookBarIntents.swift, the draft's focus filter type); return profile kept only in memory. Check: owner, unit. Slice 8: `NookBarFocusFilter`, a `SetFocusFilterIntent` with an optional profile, in the app target (ADR-FURL-2026-10-22-004); macOS performs it with no profile once a Focus ends, and a filter with no profile chosen acts the same; the profile to return to is `profiles.focusFilterReturn` in `settings.json`, and with nothing stored an end does nothing; a refusal sets the notice and logs, opening no window; `make sign-check CONFIG=Release` finds the filter in the bundle's App Intents metadata, and whether macOS 27.2 performs it is the owner's check (finding 6).
- **PROF-04** [MUST] NookBar exports profiles as a JSON envelope (format name, version 1, profiles) and imports such a file all-or-nothing: file size at most 1 MB, at most 50 profiles in total, valid UTF-8 JSON, a supported version, names of 1 to 64 characters without control characters, keys of at most 256 characters without control, format or separator characters, no key in two zones of one profile, at most 500 keys per profile, symbols from the allow-list, unknown fields ignored, and new UUIDs for every imported profile.
  - Given an export of two profiles, When imported on a Mac with none, Then two profiles exist with new IDs and none is applied.
  - Given an imported key for an app that is not installed, When imported, Then it is kept as an absent key.
  - (neg) Given a 1 MB + 1 byte file, When imported, Then it is refused before decoding.
  - (neg) Given a profile with the same key in visible and hidden, or a name of control characters, or version 2, When imported, Then the whole file is refused and profiles.json is unchanged.
  - (neg) Given a file with a rules or shellCommand field, When imported, Then those fields are ignored and nothing outside profiles is touched.
  - Draft: implemented (exportJSON, importJSON: 1 MB, 50, 64; tests); bare array with no version, new IDs only on clash. Check: smoke, snapshot, unit. Slice 8: the envelope is `{"format": "nookbar-profiles", "version": 1, "profiles": [...]}`, each profile with its name, symbol, lock, Focus Mode list and arrangement, never its ID or unplaced keys; a missing symbol, lock or list takes its default, a missing name or arrangement, or a file with no profile, refuses the file; the Focus Mode list takes at most 500 keys too; Import… checks the file's size before reading it. Check: unit and snapshot (the panels are the owner's run).
- **PROF-05** [MUST] WHEN a scan finds an item whose key the active profile has never contained and whose identity is stable, NookBar places it in the profile's default zone for new items (Hidden unless the user chose otherwise) and, unless the profile is locked, records it there.
  - Given default Hidden and a newly installed app's item appears at the far left, When scanned, Then it is moved to the hidden zone and recorded.
  - Given an app absent when the profile was saved that launches later, When scanned, Then it keeps its saved zone (it is not new).
  - (neg) Given an item with only a positional identity, When scanned, Then it is not moved and not recorded.
  - (neg) Given a fixed item (Clock, Control Center), When scanned, Then it is never moved.
  - Draft: implemented (Settings.newItemZone default hidden; ArrangementPlanner.target; tests). Check: owner, unit. Slice 8: the zone for new items stays one setting for every profile (`menuBar.newItemZone`, Q5 of SPEC-FURL-2026-11-09-010), and a locked profile's new items are placed but not recorded.
- **PROF-06** [MUST] WHILE the active profile is locked, NookBar refuses layout edits in its own arrangement editor, writes nothing into the profile, and moves an item that the user ⌘-drags back via `ScanTrigger.userDrag` (triggered when `PointerRevealController` detects `.leftMouseDragged` + `.leftMouseUp` starting in `MenuBarGeometry.menuBarContains` without synthetic tag; active for both locked and unlocked profiles so Settings › Menu Bar stays in sync, routed through `UserDragSync` with a `350 ms` follow-up or a temporary `.alwaysHidden` lease when zones are collapsed) or at the next scan; applying a profile, Focus Mode and Clean Setup still work and do not write into it. Swallowing the drag with an event tap needs Input Monitoring and its own decision first (Q4 of SPEC-FURL-2026-11-10-005).
  - Given a locked active profile and Accessibility granted, When the user ⌘-drags an item, Then the next scan moves it back and a notice names the lock
  - Given a locked profile, When another profile is requested, Then the switch runs normally
  - (neg) Given a locked profile and a drag, When the scan arrives, Then the profile file is unchanged
  - Draft: partial: draft only refuses saving into a locked profile; drags themselves are not blocked. Check: owner, snapshot, unit. Slice 8: Settings › Menu Bar refuses drops and chip menus, Settings › Secondary Bar refuses group moves, and Keep This Layout is refused, all naming the lock; the move back runs on a reading HIDE-19's gate records, once for each arrangement read.
- **PROF-07** [MUST] WHEN a profile is requested and Accessibility is granted and every item identity is stable, NookBar computes the fewest ⌘-drags (longest common subsequence over the current and target slots), runs them one at a time with fresh positions before each, reports progress (n of m), can be cancelled, and the requested profile becomes the active one only when a final scan matches it.
  - Given current order a b c d and target a c b d, When planning, Then exactly one move is produced.
  - Given current equals target, When switching, Then zero moves and the profile is active at once.
  - (neg) Given a drag that fails on move 2 of 5, When the switch runs, Then it stops, the previous profile stays active, nothing is saved, and the user sees the layout-not-reached notice.
  - (neg) Given Zoom, Mission Control, Spotlight or a Space change during a drag, When moving, Then the drag is not started or is released where it began and the mouse button is never left pressed.
  - Draft: implemented (ArrangementPlanner.moves, apply; tests with fakes). Check: unit. Gate: G2. Slice 8: Stop ends a run before its next drag (`cancelled`); a failed or stopped switch that posted a drag marks the layout unsettled, and the profile it reached takes its last reading unless locked.
- **PROF-09** [MUST] WHILE any item has only a positional identity, or Accessibility is not granted, or NookBar's own items are not found, NookBar neither saves into a profile, nor creates one from the current layout, nor starts a switch, and tells the user which condition applies.
  - Given Accessibility is not granted, When the user applies a profile, Then the notice says Accessibility is needed, the active profile is unchanged and no drag is posted.
  - (neg) Given Control Center items that could not be named, When a scan arrives, Then nothing is saved (ADR-FURL-2026-11-06-001).
  - Draft: implemented in the model (arrangeRefusal), but the Settings Apply path changed in-app state without Accessibility. Check: smoke, snapshot, unit. Slice 8: a switch, Focus Mode and Clean Setup need Accessibility and leave to post (a copy that records refuses them), New Profile Accessibility only; smoke step 17 sees a profile's shortcut and Focus Mode's refused in a copy that records.
- **PROF-10** [MAY] WHEN the macOS 27 status-item concealer is available and verified, NookBar switches profiles by changing the concealer's allow-list instead of dragging, so the switch completes within 100 ms.
  - Given a working concealer on macOS 27.2, When a profile is requested, Then no drag is posted and the visible set matches the profile within 100 ms.
  - (neg) Given the private framework fails to load or its classes are missing, When a profile is requested, Then NookBar uses the drag path and logs the fallback.
  - Draft: missing for profiles (the draft has the concealer C1-C4 but its profile switch still drags). Gate: G6.
  - Not built in slice 14: it waits for HIDE-20's concealer (Q2 of SPEC-FURL-2026-11-10-005).
- **PROF-11** [SHOULD] NookBar persists the profile to return to (after Focus filter, Clean Setup or Focus Mode) in its settings, so a quit or crash does not lose it.
  - Given Focus filter on and NookBar quit then restarted, When the Focus turns off, Then the original profile is restored.
  - (neg) Given the remembered profile was deleted meanwhile, When returning, Then the first profile is used and a notice says so.
  - Draft: missing (kept in memory). Check: unit. Slice 8: `settings.json` keeps `profiles.focusFilterReturn` and `profiles.mode`, written at once; after Focus Mode and Clean Setup the profile to return to is the profile in use, which `profiles.json` keeps; Reset All Settings keeps both.

### Menu bar styling (STYLE)

NookBar paints its own mouse-transparent window per display behind the menu bar's content; it changes no system setting, and turning the style off restores Apple's look exactly.

- **STYLE-01** [MUST] NookBar paints a display's menu bar style in one borderless, non-activating, mouse-transparent window per styled display, at the menu bar's own window level (CGWindowLevelForKey(mainMenuWindow), 24 on macOS 27.2, resolved at run time and never hard-coded), ordered so the system's menu titles and status items draw above the paint and every click, hover and drag in the bar reaches the system.
  - Given style Solid on the external display, When the overlay window exists, Then ignoresMouseEvents is true, canBecomeKey and canBecomeMain are false, its level is the menu bar level read at run time, and its frame equals that display's bar
  - Given the overlay is up on macOS 27.2, When smoke reads the window list front to back, Then the overlay sits in the order the S0 spike fixed relative to the Window Server's Menubar window of that display
  - (neg) Given a build whose overlay is ordered differently from what S0 fixed, When make smoke reads the window list, Then smoke fails
  - Slice 11: the overlay is ordered in transparent and paints only once the window list shows it behind its display's Menubar window; the Window Server lists a new window some 50 ms after the order (2026-11-10), so NookBar reads the list 50 ms later and every 50 ms after, at most ten times, and hides an overlay found in front of the bar or never listed. Smoke reads NookBar's own log of that check.
  - Draft: implemented (UI/StyleOverlay.swift makeWindow); no test; the draft claims a manual check on macOS 26.6 that a level one lower hides the paint behind the bar (unverified here). Check: smoke, snapshot, unit. Gate: G9.
- **STYLE-02** [MUST] NookBar fills the bar with the chosen fill: none, a solid colour with alpha, a two-colour linear gradient, or a system blur material; with fill none it paints no fill. Slice 11 fixes the materials as four, Menu, Sidebar, HUD and Under Window, blended behind the window and always active.
  - Given fill Solid with colour 0.1,0.1,0.12 alpha 0.6, When the overlay draws, Then the layer's background resolves to that sRGB colour and alpha.
  - Given fill Gradient with two colours, When the overlay draws, Then the gradient layer has exactly those two stops, left to right.
  - Given fill Material, When the overlay draws, Then an NSVisualEffectView with the chosen material and behind-window blending fills the bar rectangle.
  - (neg) Given a colour channel of NaN or 3.0 read from a file, When the style decodes, Then the channel clamps into 0 to 1 and the style still loads.
  - Draft: implemented (Core/Appearance.swift MenuBarFill: none, solid, gradient, vibrancy; SwiftUI .ultraThinMaterial); fill rendering untested. Check: snapshot, unit.
- **STYLE-03** [MUST] NookBar draws a border of 0 to 3 pt with a chosen colour, insets floating bars or capsules horizontally by 0 to 16 pt and vertically by 0 to 6 pt, optionally blacks out notched MacBook menu bars (`blackoutNotch`, painting nothing on non-notched displays when no other style attribute is active), and rounds the painted bar's corners by 0 to 20 pt, limiting the visible radius to half the bar height and drawing the border inside the bar rectangle (`SPEC-FURL-2026-11-18-002`, `ADR-FURL-2026-11-18-002`).
  - Given radius 12 and border 2 pt on a 30 pt bar, When the overlay draws, Then the layer's cornerRadius is 12 and borderWidth is 2.
  - Given radius 20 on a 30 pt bar, When the overlay draws, Then the effective radius is 15.
  - (neg) Given radius 25 or border 9 in a settings file, When the style decodes, Then they clamp to 20 and 3.
  - (neg) Given radius NaN or infinity, When the style decodes, Then radius becomes 0.
  - Draft: implemented (MenuBarStyle cornerRadius 0...20, borderWidth 0...3, clamped); limits tested, drawing not. Check: snapshot, unit.
- **STYLE-04** [MUST] WHEN shadow is on, NookBar draws a soft drop shadow below the bar's bottom edge with fixed parameters, extending the overlay window below the bar by the shadow's extent, and the extension stays mouse-transparent.
  - Given shadow on and a 30 pt bar, When the overlay frame is computed, Then its height is the bar height plus the shadow extent (4 pt, set by slice 11: the 4 pt gap above the secondary bar, so that the bar's top edge sits below the shadow; blur 3 pt, opacity 0.35, 1 pt down) and its top edge equals the display's top edge.
  - Given shadow on, When the overlay window is inspected, Then ignoresMouseEvents is still true.
  - (neg) Given shadow off, When the overlay frame is computed, Then its height equals the bar height exactly.
  - Draft: implemented (Appearance.shadow; 3 pt padding inside a bar-height window, so the shadow was clipped); untested. Check: snapshot, unit.
- **STYLE-05** [MUST] WHEN per-display styles are on, NookBar keeps one style per display, keyed by the display's UUID (CGDisplayCreateUUIDFromDisplayID) with the display's localized name stored beside it for the Settings label, and uses the shared style for any display without its own.
  - Given two displays with styles A and B, When the display IDs change after a restart (here IDs 1 and 2 with UUIDs 37D8832A-... and 39EC9B15-...), Then each display keeps its style because the key is the UUID.
  - Given per-display off, When the display set changes, Then every display shows the shared style.
  - Given an external display unplugged and plugged back in, When it returns, Then its saved style returns.
  - (neg) Given a display never seen before, When it appears with per-display on, Then it gets the shared style and no saved entry is overwritten.
  - (neg) Given two displays with the same localized name, When styles are looked up, Then they stay separate because the UUID differs.
  - Draft: implemented (StyleSettings.perDisplay keyed by the NSScreenNumber as text, which is not stable across restarts); Core lookup tested. Check: snapshot, unit.
- **STYLE-06** [MUST] WHEN the user edits the fill, NookBar compares the fill's effective colour (alpha-composited over the known backdrop colour when there is one) with the menu bar's foreground colour, white or black taken from the appearance of NookBar's own status item button (fallback: the app appearance), and shows a warning, never an error, when the WCAG contrast ratio is below 3:1; when the backdrop is unknown it shows no warning.
  - Given fill Solid white alpha 0.5 over a wallpaper strip of WCAG luminance 0.8 and a dark appearance (white icons), When the check runs, Then the ratio is 1.1 and the warning shows. (Slice 11 replaced alpha 0.9 with no backdrop known, whose ratio is 1.0: with no backdrop a fill of alpha 0.3 or more counts as its own colour, a fill more translucent is not judged, a gradient counts its worse end, and no fill takes the backdrop.)
  - Given fill Solid near-black alpha 0.8 and a dark appearance, When the check runs, Then the ratio is above 3 and no warning shows.
  - Given fill Material and an unreadable wallpaper, When the check runs, Then the state is unknown and no warning shows.
  - (neg) Given a poor-contrast fill, When the user presses Apply, Then the style still applies (the warning never blocks or changes the style).
  - (neg) Given fill alpha below the translucency threshold with no backdrop known, When the check runs, Then no warning shows.
  - Draft: implemented as a stub (RGBAColor.luminance and contrast tested; hasPoorContrast(menuBarIsDark:) skips alpha <= 0.3; the Settings flag is NSApp.effectiveAppearance; the prototype's sampleDesktopBackgroundLuminance returns the constants 0.2 or 0.8, it samples nothing). Check: owner, snapshot, unit. Gate: G7.
- **STYLE-07** [MUST] NookBar meets measured style budgets on every display: while the style is unchanged the overlay triggers no redraw and no display link runs; during a style transition at least 95 percent of frame intervals stay within 1.25 times the display's nominal interval (60 Hz and 120 Hz displays); and styling all displays raises NookBar's memory footprint by no more than 15 MB over the same run with style off (budget meaning: see the owner question).
  - Given style on and no change for 10 s, When the harness counts overlay draws and active display links, Then both are 0.
  - Given a scripted 1 s transition on the 120 Hz built-in display, When the harness records CADisplayLink intervals, Then the 95th percentile is at most 10.4 ms.
  - Given a scripted transition on the 60 Hz external display, When recorded, Then the 95th percentile is at most 20.8 ms.
  - Given every style feature on for all displays, When footprint is read after a 10 s warm-up with style off then on, Then the difference is at most 15 MB.
  - (neg) Given a harness run with a deliberately slow draw added, When the check runs, Then it fails (the check is seen failing before it is trusted).
  - Slice 11 measures it in `make measure`: a second idle run with a material, a radius, a border and the shadow on every display (0 looks drawn after launch, the CPU and wakeup budgets of PERF-02, and the footprint delta), and `-NookBarStyleBench run` fading each overlay for 1 s, graded on the intervals between that display's display link time stamps, the first left out, with at least half the nominal frames (a link that stalls, finding 20, is measured once more; `-NookBarStyleBench slow` blocks 25 ms a frame to see it fail).
  - Draft: partial: claimed in spec 4.9 and 6, nothing measured (no FPS meter, signpost, XCTMetric or footprint script anywhere). Check: measure.
- **STYLE-08** [MUST] WHEN the style is off (the default; no fill, no border, no shadow, no pills), NookBar creates no overlay window and the menu bar looks as Apple draws it; quitting, SIGTERM and a crash also leave no NookBar window in the bar; NookBar never writes a system setting to change the bar's look.
  - Given a fresh install, When NookBar launches, Then the Window Server list holds no NookBar window at layer 24.
  - Given style on, When the user presses Use the macOS Look, Then the overlay windows close and the style resets to fill none, border 0, shadow off.
  - Given style on, When NookBar receives SIGTERM, Then it removes the overlays within the existing 2 s quit budget.
  - (neg) Given style on, When NookBar is killed with kill -9, Then the window list holds no window owned by that process (the Window Server drops a dead process's windows).
  - (neg) Given any style, When NookBar runs, Then it never writes Show menu bar background, Reduce Transparency or any key in another domain (a test over the defaults port).
  - Draft: implemented (MenuBarStyle.isActive; orderOut); untested. Check: smoke, snapshot, unit.
- **STYLE-09** [SHOULD] WHEN `layoutMode` is `.pills` or `.splitBar` and NookBar knows the visible items' frames (and `menusEnd` for `.splitBar`) from Accessibility, NookBar paints either rounded pills behind each visible item or two split capsules around the Apple/frontmost-app menus and visible status items (avoiding any notch and merging when the gap is under 12 pt); without Accessibility it paints no capsules and says why in Settings (`SPEC-FURL-2026-11-18-002`).
  - Given pills on, three visible items with known frames and the Accessibility grant, When the overlay draws, Then three pill layers sit at those frames padded by a fixed margin, each with the style's radius, border and shadow.
  - Given a frame that falls outside the display's bar rectangle, When pills are laid out, Then that item gets no pill.
  - (neg) Given pills on and no Accessibility grant, When the overlay draws, Then no pill is drawn, the bar is painted as one bar or not at all, and Settings shows the reason.
  - (neg) Given an item known only by position (ADR-FURL-2026-11-06-001), When pills lay out, Then it is skipped, never guessed.
  - Draft: implemented (MenuBarStyle.separatePills; MenuBarStyleView draws pills from model.items frames); not in the matrix, mentioned in spec section 7; untested. Check: snapshot.
  - Slice 14 (SPEC-FURL-2026-11-10-005): Pills Behind Items in Settings › Appearance, one switch for every display; a pill is its item's frame 2 pt wider on each side and 2 pt short of the bar at its top and bottom, its radius at most half its height, behind items with a stable name, Apple's items and NookBar's icon, groups and widgets, never a divider or spacer. The pills come from every reading of the bar; when the zones expand, existing pills stay visible, when they collapse only items left of the collapsed boundary on that display prune at once, and one reading 300 ms after the last change syncs exact positions so pills and Split Bar capsules never flash off. An item that changes width with no zone change leaves pills behind until the next reading, and an item macOS hides under the front app's menus keeps its pill where the reading put it (Q8).
- **STYLE-10** [MUST] NookBar offers Settings > Appearance with 6 one-click `StylePreset`s, `Bar Layout` (`Full Bar`, `Split Bar`, `Pills Behind Items`), the fill, colour pickers, corner radius, horizontal and vertical floating insets, border width and colour, shadow, `Black Out Notch`, pills, a per-display switch with a display picker, a contrast warning and Use the macOS Look, plus optional per-profile `ProfileAppearance` bundling in Settings > Profiles (`saveAppearance`/`clearProfileAppearance` and `ProfileTransfer` round-trip); changes apply live and persist across launches; every string has a reviewed Vietnamese translation (`SPEC-FURL-2026-11-18-002`).
  - Given the Appearance pane, When the user picks Gradient, Then two colour wells appear and the overlay changes within one run-loop turn.
  - Given a style saved and NookBar relaunched, When it starts, Then the same style paints.
  - Given language vi, When make snapshots draws the pane, Then every label is Vietnamese and StringCatalogTests passes.
  - (neg) Given a `settings.json` that cannot be read, such as one with a `NaN` token in a colour, When NookBar starts, Then it sets the file aside as an unreadable copy (DATA), uses the default style and paints no bar. (Slice 11 keeps the style in `settings.json`, under `appearance`, so there is no style file of its own; a value it cannot read is clamped or takes its default.)
  - Draft: implemented (UI/SettingsPanes.swift AppearancePane; settings.json); the pane was only partly read and has no tests. Check: snapshot.
- **STYLE-11** [MUST] WHEN a display is added or removed, its size, scale or notch changes, the Mac wakes, or the active Space changes, NookBar rebuilds the overlay set so each styled display has exactly one overlay on its current bar rectangle and no overlay remains on a removed display.
  - Given two displays styled, When the external display is unplugged, Then its overlay closes and the built-in display's overlay stays.
  - Given the built-in display (safeAreaInsets.top 32, bar window 33 pt observed), When its overlay rectangle is computed, Then it covers the bar: `MenuBarGeometry`'s 32 pt, down to the bottom of the Window Server's 33 pt Menubar window when the window list shows it at most 2 pt taller (slice 11).
  - Given the overlay uses canJoinAllSpaces, When the user switches Space, Then the overlay is present in the new Space.
  - (neg) Given didChangeScreenParameters fires twice in a row, When overlays update, Then there is still one overlay per display.
  - Draft: implemented (StyleOverlayController.update; bar height = frame.maxY - visibleFrame.maxY with a 24 pt floor); untested. Check: smoke, unit.
- **STYLE-12** [MUST] WHEN the system menu bar is not shown on a display (a full-screen Space, or automatic hiding set to Always), NookBar hides that display's overlay, and shows it again when the bar returns, so no strip of paint covers the top of an app or full-screen content.
  - Given an app in full screen on the built-in display with the bar hidden, When the detector sees no Menubar window on that display, Then the overlay is ordered out.
  - Given the bar returns, When the detector sees the Menubar window on screen, Then the overlay is ordered back in.
  - (neg) Given a detector that cannot decide (window list unreadable), When the overlay updates, Then it hides the overlay rather than risk painting over content.
  - (neg) Given the menu bar set to hide itself, so that the display's visible frame leaves it under 24 pt, When the overlays are built, Then that display gets none: no check follows the bar as it slides away (slice 11, Q2 of SPEC-FURL-2026-11-10-002).
  - Draft: missing (the draft set .fullScreenNone, which only stops the overlay itself becoming full screen, and never checked whether the bar was visible). Check: owner, smoke, unit.
- **STYLE-13** [MAY] NookBar offers a Liquid Glass fill (regular or clear, with an optional tint) on macOS 26 and later, built with NSGlassEffectView.
  - Given fill Glass clear with a tint on macOS 27.2, When the overlay draws, Then an NSGlassEffectView with that style and tint fills the bar rectangle.
  - Given a macOS 26 build, When Glass is chosen, Then it works with NSGlassEffectView (26.0) and effectIsInteractive stays off (27.0 only).
  - (neg) Given Reduce Transparency is on, When Glass is chosen, Then the Settings pane shows that macOS draws it opaque.
  - Draft: missing (draft has only .ultraThinMaterial). Check: snapshot.
- **STYLE-14** [SHOULD] WHEN Reduce Transparency or Increase Contrast is on, NookBar treats material and glass fills as opaque in the contrast check, tells the user in Settings, and updates when the option changes.
  - Given Reduce Transparency on and fill Material, When the Appearance pane shows, Then a note says macOS draws materials opaque.
  - Given the user turns the option off, When NSWorkspace.accessibilityDisplayOptionsDidChangeNotification fires, Then the note disappears.
  - (neg) Given both options off (as on this Mac), When the pane shows, Then no note shows.
  - Draft: missing. Check: snapshot, unit.
- **STYLE-15** [SHOULD] WHEN the fill is none, translucent or a material, NookBar estimates the average luminance of the wallpaper strip behind each display's bar from the desktop image file (NSWorkspace.desktopImageURL and options, downsampled with ImageIO), feeding STYLE-06, and reports unknown when it cannot.
  - Given a JPEG wallpaper outside protected folders with fill scaling and clipping, When the sampler runs, Then it returns the mean luminance of the top bar-height rows of the scaled, cropped image.
  - (neg) Given a wallpaper inside Documents, Desktop or Downloads, When the sampler would read it, Then it skips the read and returns unknown, so no Files and Folders prompt appears (a design rule: a TCC prompt there is unverified but likely).
  - (neg) Given a dynamic, video or Aerial wallpaper whose URL is not a decodable still, When the sampler runs, Then it returns unknown.
  - (neg) Given a decode error or an image over the size cap, When the sampler runs, Then it returns unknown within a fixed time and logs no path.
  - Draft: missing (prototype stub returns constants; draft has no sampler). Check: owner, unit.
- **STYLE-16** [MAY] WHEN the user has already granted Screen Recording to NookBar and opts in, NookBar measures the exact luminance of each bar rectangle with a ScreenCaptureKit rectangle screenshot that excludes NookBar's own overlay windows.
  - Given the grant and opt-in, When the check runs, Then it reads the strip through SCScreenshotManager.captureImage(in:) (macOS 15.2) or captureImage(contentFilter:configuration:) (14.0) and averages its luminance.
  - (neg) Given no grant, When the opt-in is chosen, Then NookBar explains the permission and does nothing until the owner grants it; it never calls CGWindowListCreateImage or CGDisplayCreateImage (obsolete in the 27 SDK).
  - (neg) Given the grant was just made and the capture returns nothing, When the check runs, Then it reports unknown and suggests restarting NookBar.
  - Draft: missing. Check: owner.
  - Slice 14 (SPEC-FURL-2026-11-10-005): Measure the Menu Bar in Settings › Appearance takes a 64 × 4 px picture of each bar through `SCScreenshotManager.captureImage(contentFilter:configuration:)`, with `SCContentFilter(display:excludingWindows:)` leaving out every window of NookBar's process, and keeps it like a wallpaper sample until the pane shows again or the displays, the Space or the options change.

### Automation (AUTO)

AppleScript, App Intents and nookbar:// links are three entrances onto one command router, `CommandRouter` in NookBarUI (slice 12), while NookBarCore keeps the closed set (`Command`), the name rule (`NameMatch`) and the results (`CommandResult`, `CommandFailure`); none of them can create or run a shell rule. No command, smoke step or script runs real AppleScript, Shortcuts or links: they are the owner's check.

- **AUTO-01** [MUST] NookBar ships an AppleScript dictionary (NookBar.sdef, suite "NookBar Suite") with five commands: `toggle hidden zone`, `open quick search`, `list items`, `click item <name> [secondary <boolean>]` and `switch profile <name>`, implemented as NSScriptCommand subclasses in the app target that only call the command router. WHEN a command cannot run, NookBar ends it with a script error number and a localized message and changes nothing.
  - Given NookBar runs, When `tell application id "com.lucasvu-labs.nookbar" to toggle hidden zone` runs, Then the hidden zone toggles and the script ends without error.
  - Given Accessibility is granted and the bar holds exactly one item whose name starts with "Wi", When `click item "wi"` runs, Then that item is clicked (primary button); with `secondary true` it is right-clicked.
  - Given no item matches, When `click item "Nope"` runs, Then the script fails with errAENoSuchObject (-1728) and the localized text "NookBar found no menu bar item named Nope.", and nothing is clicked. (neg)
  - Given Accessibility is not granted, When `list items` runs, Then the script fails with a localized error saying Accessibility is needed; it never returns an empty list as if the bar were empty. (neg)
  - Given the built app, When `sdef <app>` is piped to `xmllint --noout --dtdvalid /System/Library/DTDs/sdef.dtd -`, Then it is valid and lists the five commands.
  - Draft: implemented. Check: owner, unit.
- **AUTO-02** [MUST] NookBar provides App Intents for Shortcuts: Toggle Hidden Items, Show All Menu Bar Items (parameter seconds, 1 to 3600, default 10), Open Quick Search and Switch Menu Bar Profile (parameter: ProfileEntity), plus an AppShortcutsProvider with at least the Toggle and Quick Search shortcuts. Every intent only calls the command router, and titles, descriptions and parameter names have English and reviewed Vietnamese text.
  - Given profiles Work and Home exist, When Shortcuts asks ProfileQuery.suggestedEntities, Then both come back by name with their IDs.
  - Given a shortcut saved with profile Work's ID, When Work is deleted and the intent runs, Then the intent throws a localized error and moves nothing. (neg)
  - Given Show All Menu Bar Items, When seconds is 0 or 5000, Then the parameter range 1...3600 rejects it before perform runs. (neg)
  - Given the built app, When Contents/Resources/Metadata.appintents/extract.actionsdata is read, Then its `actions` hold the four intents, `entities` and `queries` hold the profile entity and its query, and `autoShortcuts` holds at least two shortcuts.
  - Draft: implemented (untested). Check: owner, unit.
- **AUTO-03** [MUST] NookBar registers one URL scheme, `nookbar`, through CFBundleURLTypes (URL name com.lucasvu-labs.nookbar) and handles `nookbar://toggle` (optional `zone=hidden|always-hidden`, default hidden), `nookbar://search` and `nookbar://profile?name=<name>`. A link is read as host plus query; anything else is ignored and logged.
  - Given NookBar runs, When `open -g -a <Debug app> "nookbar://toggle"` runs, Then the hidden zone toggles and the log has one line naming the command kind and source `url`.
  - Given the same, When `nookbar://toggle?zone=always-hidden` arrives, Then the always-hidden zone toggles.
  - Given the built Info.plist, When CFBundleURLSchemes is read, Then it is exactly [nookbar], so a link in the draft's legacy scheme is not routed to NookBar. (neg)
  - Given `nookbar://toggle?zone=bogus`, When it arrives, Then nothing happens and the log says it was ignored. (neg)
  - Draft: implemented. Check: owner, unit.
- **AUTO-04** [MUST] NookBar handles these further links: `show?zone=<zone>&seconds=<n>` (n from 1 to 3600, clamped; the zone closes again after n seconds through the RULE-09 lease), `hide`, `bar` (open the secondary bar), `settings?section=<section>`, `focus` (NookBar's own Focus Mode) and `profile?id=<UUID>`. A present but non-numeric `seconds` makes the link invalid.
  - Given NookBar runs, When `nookbar://show?zone=hidden&seconds=10` arrives, Then the hidden zone shows and closes after 10 seconds unless another lease holds it open.
  - Given `show?seconds=99999`, When it arrives, Then it is clamped to 3600 seconds.
  - Given `show?seconds=abc`, When it arrives, Then it is ignored; it does not show the zone with no expiry. (neg)
  - Given `profile?id=not-a-uuid`, When it arrives, Then nothing happens. (neg)
  - Given `settings?section=unknown`, When it arrives, Then Settings opens at its default section.
  - Given `profile?id=<UUID of Work>`, When it arrives, Then NookBar switches to Work exactly as the Switch Profile command does.
  - Draft: implemented (B1). Check: owner, unit.
- **AUTO-05** [MUST] NookBar decides which item or profile a name from AppleScript, Shortcuts or a link means by one rule in NookBarCore: the only exact match ignoring case and diacritics, else the only name that starts with it; blank, missing or ambiguous names match nothing, so a script never acts on a guess.
  - Given profiles "Work" and "Workshop", When the name is "work", Then "Work" is chosen (exact beats prefix).
  - Given the same profiles, When the name is "Wor", Then nothing is chosen (two prefix matches). (neg)
  - Given an item named "Café", When the name is "cafe", Then it is chosen.
  - Given a blank or whitespace name, When it is matched, Then nothing is chosen. (neg)
  - Draft: implemented. Check: unit.
- **AUTO-06** [MUST] Outside commands (AppleScript, Shortcuts, links) never remove items, never create, edit, approve or run a rule's shell command, and never export data; the strongest effects are showing a zone for a limited time, opening windows, clicking an item and switching to an existing profile. WHEN a command arrives before NookBar has finished launching, NookBar holds it and runs it once ready. NookBar logs each command by kind, source and result only, never by item or profile name.
  - Given NookBar is not running, When `open -g -a <Debug app> "nookbar://settings?section=general"` runs, Then NookBar starts and opens Settings once.
  - Given `nookbar://approve?command=x` or any unknown host, When it arrives, Then it is ignored and logged as ignored. (neg)
  - Given a `show?seconds=60` lease is running, When NookBar receives SIGTERM, Then it quits with every item shown (the existing safety rule).
  - Given a click item command for a name, When it is logged, Then the log line holds the command kind and result but not the name. (neg)
  - Given Accessibility is not granted, When `toggle` or `show` arrives, Then it still works through the dividers; click, switch profile and list items fail with a localized message naming Accessibility.
  - Draft: partial (no queue, no tests of the glue). Check: owner, unit.
- **AUTO-07** [SHOULD] NookBar provides a Click Menu Bar Item intent (parameters: an item entity and a secondary-click flag) whose ItemEntity and EntityQuery offer items only while every item's name is known (ADR-FURL-2026-11-06-001).
  - Given Accessibility is granted and item names are known, When Shortcuts asks ItemQuery.suggestedEntities, Then the named third-party items come back.
  - Given item names are unknown, When Shortcuts asks for suggestions, Then the list is empty and the intent fails with a localized message if run. (neg)
  - Given an entity whose item has since disappeared, When the intent runs, Then it throws and clicks nothing. (neg)
  - Draft: missing (new). Check: owner, unit.
- **AUTO-08** [MUST] NookBarCore reads every `nookbar://` link of AUTO-03 and AUTO-04 into exactly one command of a closed set, or none: `toggle` and `show` take Hidden without `zone`, `show` lasts 10 s without `seconds` and clamps it to 1 to 3600, an unknown `section` opens General, any other wrong value or unknown host makes the link invalid, and no command removes items, touches rules or shell commands, or exports data (AUTO-06).
  - Given `nookbar://show?zone=hidden&seconds=99999`, When read, Then it is show Hidden for 3600 s.
  - (neg) Given `nookbar://approve?command=x` or `nookbar://show?seconds=abc`, When read, Then there is no command.
  - Draft: split from AUTO-04 and AUTO-06 (slice 1, 2026-11-06); their handling stays in slice 12. Check: unit.
## 6. Private and undocumented calls

| Call | Adapter | For | Fallback |
|---|---|---|---|
| MenuBarClientCore.framework: `MBAssessmentModeConfiguration` (`initWithAllowedSystemItems:allowedBundleIdentifiers:`) and `MBAssessmentModeAssertion` (`activateWithConfiguration:completionHandler:`, `invalidate`), loaded with `dlopen` and called through the Objective-C runtime | concealer adapter in NookBarPlatform | HIDE-20 and PROF-10 on macOS 27. It is off by default and used only if G6 passes. | divider lengths (HIDE-31) |
| `NSStatusItemSpacing` and `NSStatusItemSelectionPadding` in the global domain, current host | spacing adapter | BAR-08 and BAR-09 (ADR-FURL-2026-11-03-005) | none; Restore deletes both keys |

These calls are public, but their behaviour matters here, so each slice rechecks them on every macOS beta:
- `kAXExtrasMenuBarAttribute` (AXAttributeConstants.h);
- the window list's menu bar windows and `CGWindowLevelForKey` levels;
- Carbon `RegisterEventHotKey`, `InstallEventHandler`, `GetEventTime` and `CopySymbolicHotKeys` (public and not deprecated in the macOS 27 SDK; SEARCH-01, SEARCH-08, SEARCH-10), and `SendEventToEventTarget` to NookBar's own target in the Debug bench of `make smoke`;
- `kCGEventSourceUserData`;
- `UAZoomEnabled`;
- an app's `kAXErrorAPIDisabled` and `kAXErrorCannotComplete` answers to a trusted scanner (finding 14);
- key-value observing of `NSWorkspace.runningApplications`, the only launch signal of an app that is a UI element (finding 15);
- `CGPreflightPostEventAccess` and tagged mouse events posted at `kCGHIDEventTap`, NookBar's ⌘-drags (HIDE-29, ADR-FURL-2026-11-08-003);
- `UAZoomEnabled`, the window list's owner process IDs, levels and bounds (the Dock's, WindowManager's, Spotlight's and Siri AI's windows), and `NSWorkspace.activeSpaceDidChangeNotification` (HIDE-24).
- CoreWLAN's `ssidDidChange` and `linkDidChange` events and `CWInterface.ssid()`, which gives a name only to an app Location is granted to (RULE-04); IOBluetooth's connect and disconnect notifications and `pairedDevices`, started only while Bluetooth is allowed (RULE-05); `IOPSNotificationCreateRunLoopSource` and the internal battery's capacity (RULE-03); `CLLocationManager.authorizationStatus`, `requestWhenInUseAuthorization` and its delegate's change, and `CBManager.authorization` with a `CBCentralManager` made only on Allow… (PERM-02); the login keychain's generic password through `SecItemCopyMatching` and `SecItemAdd` (RULE-11); `posix_spawn` with `POSIX_SPAWN_SETPGROUP`, `SETSIGDEF`, `SETSIGMASK` and `CLOEXEC_DEFAULT`, and `killpg` (RULE-12); the wake, clock, time zone and day notifications (RULE-06).
- `SCScreenshotManager.captureImage(in:)` for item pictures, only while `CGPreflightScreenCaptureAccess` is true (BAR-02), `NSWorkspace.menuBarOwningApplication` and the front app's `kAXMenuBarAttribute` read in NookBarScanner (HIDE-06), windows at the pop-up menu level after a delegated click (BAR-13), and global and local `NSEvent` mouse monitors with a non-activating panel (BAR-01, BAR-14).
- App Intents' `SetFocusFilterIntent`, its `perform()` with default values once a Focus ends, and `current` read at launch, for NookBar's Focus filter (PROF-03), which finding 6 says may not fire on macOS 26.5.
- `NSScreen`'s `safeAreaInsets`, `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` for the notch, its `localizedName` for Settings, and `CGDisplayCreateUUIDFromDisplayID` (ColorSync, through AppKit) on its `NSScreenNumber` for the display's UUID (HIDE-08, HIDE-09).
- The window list's order front to back at `CGWindowLevelForKey(.mainMenuWindow)`, the Window Server's Menubar windows found by their owner and bounds, and NookBar's own by their window numbers (STYLE-01, STYLE-12); `NSVisualEffectView`, `NSGlassEffectView` (macOS 26) and `CAGradientLayer` for the fills; `NSWorkspace.desktopImageURL(for:)` and `desktopImageOptions(for:)` with ImageIO's thumbnails for the wallpaper strip, never in a folder macOS guards with a prompt (STYLE-15); and `NSWorkspace`'s accessibility display options and their change notification (STYLE-14).

## 7. Findings that changed the design

These are checked against the macOS 27 SDK and this Mac on 2026-11-03; S0 revised findings 1 and 3 and added 10 to 13 on 2026-11-04, slice 3 answered two points of finding 6 and added 14 to 17 on 2026-11-07 and 2026-11-08, slice 4 added 18 to 22 and slice 5 added 23 to 25 on 2026-11-08, and G10 added 26 and 27, the fix that followed it 28, slice 7 29 and 30, and the zones fix after slice 6's T10 31, on 2026-11-09; G11 added 38 on 2026-11-20, its run after SPEC-FURL-2026-11-20-001 added 39, and the owner's capture of the built-in display's menu bar added 40 that day.

1. **AppKit caps a status item's length, and macOS drops long dividers well before that.** AppKit's text in the dyld cache reads "attempt to set length of status bar item to %.2f (maximum is %ld)", and S0 saw "maximum is 10000". The real limit is lower: on macOS 27.2 a divider longer than about 1200 pt on a 2560 pt display is dropped, and the items it pushed come back, while `length` still reads back the value set. The draft's divider of the widest screen plus 500 pt would be dropped. Hence HIDE-31 and gate G1.
2. **macOS 27.2 draws the bar in the Window Server.** The visible menu bars are Window Server windows named "Menubar" at layer 24: 30 pt on the external display and 33 pt on the notch display. MenuBarAgent's windows are off screen, and no item has a window of its own. Accessibility is therefore the only per-item source. This is why HIDE-18 and BAR-02 were rewritten, and why gates G3 and G7 exist.
3. **The concealer is open to a locally signed build, but hides system items.** The macOS 27 concealer is in MenuBarClientCore, and its selectors appear in the dyld cache. MenuBarAgent checks `com.apple.private.menubar.*` entitlements per connection, yet S0's Debug build, signed with this Mac's own identity, apparently got an assertion: the completion ran with a zero first argument, and 0.14 s and 0.17 s after activation, in two runs, fewer of MenuBarAgent's own items were on the menu bar. An allow-list of bundle identifiers does not keep MenuBarAgent's items, the system items need entries of their own, and Accessibility names none of them. Its `disable-user-hiding` entitlement hints that assessment mode could also block the user's own hiding. Ad hoc and Developer ID builds are not measured. Hence gate G6, off by default.
4. **Bar height on the built-in display is 32 pt.** Both `frame.maxY - visibleFrame.maxY` and `safeAreaInsets.top` give 32 pt; the Menubar window is 33 pt; the external display gives 30 pt. One geometry function in NookBarCore serves HIDE-08, BAR-10 and STYLE-11, and S0 fixes its rule. Slice 10 made it `MenuBarGeometry.menuBar(on:)`: the larger of the two heights, the notch between the auxiliary top areas, and the secondary bar's top 4 pt below; slice 11's overlay also covers the Menubar window's 33rd point when the window list shows it.
5. **The draft's dictionary is invalid.** The draft's sdef fails `/System/Library/DTDs/sdef.dtd`, because the list flag belongs on a `<type>` child (AUTO-01).
6. **Unverified so far:**
   - whether NSWorkspace launch notifications cover menu bar agents (RULE-02): slice 3 found that they do not for one opened with `open` (finding 15);
   - the Focus filter, which reportedly stopped firing on macOS 26.5 (PROF-03);
   - whether NookBarScanner needs its own Accessibility grant (SCAN): it does not (finding 14).
7. **Release needs entitlements that Debug hides.** With the Hardened Runtime, Release builds need entitlements for Apple Events (RULE-14) and Location (RULE-04) that Debug builds do not show. Each such slice checks a Release build.
8. **The draft left data in the owner's folder.** The data folder already holds the draft's `settings.json` and `profiles.json`, with no schema version. The new store versions every file and sets the old ones aside instead of migrating them (DATA).
9. **Other software skews measurements on this Mac.** Running another third-party menu bar manager (which adds its own menu bar windows), and the owner's Switchboard, whose HUD is a layer-27 window, both distort window-list and drag measurements, so S0 runs without another menu bar manager and ignores Switchboard's window.
10. **A full-screen video hides the main display's menu bar, and Accessibility does not say so.** With a YouTube video in full screen in Chrome, the Window Server takes the main display's Menubar window off screen and pictures show the video, while Accessibility kept listing the items with stale frames in one case and dropped most of them in another, listed no item added meanwhile, and `NSApp.currentSystemPresentationOptions` read 0. A window in full screen keeps the bar when macOS is set not to hide it. The Menubar window is therefore the signal (S0's sixth condition reads it), and HIDE-19 saves nothing while it is off screen.
11. **System items come and go without names.** The privacy indicators (the microphone's, for one) and Now Playing are unnamed MenuBarAgent items that appear while something uses them. They shift the items beside them, and only their position tells them apart (HIDE-18).
12. **The menu bar keeps moving for about 20 s after an item is added or removed.** On macOS 27.2 the clock moved 3 pt and came back about 21 s after S0 removed an item, in each of five runs. Accessibility frames read in that time can be off, so HIDE-19 treats the layout as unsettled then.
13. **Synthetic presses do not fire Carbon hotkeys; real ones do.** On macOS 27.2 a tagged press posted at the HID level passes as a plain key, even with the modifier keys posted as events of their own, and a registered hotkey's handler never runs, while the owner's real press ran it. The hotkey checks of SEARCH-01, SEARCH-05, SEARCH-06, SEARCH-08 and HIDE-11 therefore call the handler path in unit tests, and a slice that adds a hotkey asks for one real press.
14. **One grant covers NookBarScanner, but not every app answers it.** tccd attributes the service's Accessibility checks to NookBar.app (`AUTHREQ_SUBJECT: subject=com.lucasvu-labs.nookbar`, `authValue=2`), so the service needs no grant of its own. With the service trusted, `AuthenticationServicesAgent` still answers `kAXErrorAPIDisabled`, and 21 background or still-launching processes answer `kAXErrorCannotComplete` within 2 ms, since they run no Accessibility server. Hence SCAN-02's and SCAN-04's outcomes and PERM-03's recheck.
15. **Apps that are UI elements post no launch notification.** A UI-element app opened with `open` posted no NSWorkspace `willLaunch`, `didLaunch` or `didTerminate`; key-value observing of `runningApplications` saw it come, not yet finished launching, and go, and 45 s at idle changed nothing. Hence SCAN-08's observing and its settle scan.
16. **A first scan is slow.** On this Mac a cold scan of 98 running apps took 516 ms, of the 50 regular and accessory ones 317 ms, and a warm scan 40 ms; 9 apps listed an extras menu bar, all accessory. Hence the apps SCAN-04 asks about and SCAN-05's retry of a scan the deadline cut short.
17. **NookBar's own item had no identifier.** Before slice 3 the icon carried only its accessibility label, so a reading could not tell it from another app's item named by its bundle. It now carries `com.lucasvu-labs.nookbar.icon` (HIDE-33).
18. **AppKit tells an app where its own items are, with no permission.** On macOS 27.2 the window of a status item's button reports the item's real frame once AppKit has placed it (x 0 before), as the item's length plus 16 pt. A length above the cap keeps the old x with the new width, and an item that no longer fits has an occlusion state without `.visible`. Items made together land in no fixed order; items made one after another each land left of the one before. Hence HIDE-33's own checks and HIDE-23's `ControlCheck`.
19. **macOS puts an item turned on again where it remembers its name.** An item whose `isVisible` goes false and true again comes back where macOS last kept its autosave name in the login session. With fresh names that was its old place every time, but after two copies with the same names had run together, both extensions came back left of the other pair, so no zone could collapse. Each change also writes `NSStatusItem VisibleCC <name>` to the app's defaults. Hence HIDE-32's extensions that stay on at 0 pt (owner, 2026-11-08).
20. **A display link can stop after one tick.** In 2 of 6 Debug runs the main display's display link ticked once and never again, while nothing else changed on the display, so a collapse's animation never ended. Hence HIDE-27's 30 Hz timer.
21. **Main-actor code can resume off the main thread.** In the app built with Swift 6.2, main-actor code that awaited an injected nonisolated closure continued on the cooperative pool and crashed in AppKit, which no SwiftPM test reproduced. NookBarUI waits through a `@concurrent` function, after which the caller's actor resumes, and `make smoke` is the check.
22. **macOS can relaunch NookBar after it is killed.** Once, 16 ms after `kill -9` of a copy with its zones collapsed, MenuBarAgent asked for a launch of NookBar, and Launch Services started the NookBar.app it prefers, here an old Debug build, with no argument; two more trials did not. A relaunched copy finds `session.lock` and keeps every zone shown (HIDE-17). `make smoke` quits such a copy before it opens the next one.
23. **Accessibility lists only the items in view.** With both zones collapsed, a Debug copy's reading listed 12 of the 15 items its launch reading had, 2 of NookBar's 5: the items of a collapsed zone, and a new item macOS puts at the far left inside it, are not in a reading. Hence HIDE-07's full readings, HIDE-19's settle clock that counts only readings with every zone shown, and slice 5's scan when the user shows every zone.
24. **The Dock keeps a display-wide window at level 20 at idle.** On macOS 27.2 the window list shows the Dock's window at `kCGDockWindowLevel` spanning the 2560 × 1440 display, so the draft's Mission Control check, a Dock window the size of a display above level 0, is always true. Hence HIDE-24's level above 20. Mission Control itself is WindowManager's: in the owner's check of 2026-11-09 on that display the Dock's window stayed at level 20 and the main menu bar window stayed on screen, and on 2026-11-13 a read-only probe that opened Mission Control twice on the built-in 1512 × 982 display saw, within 0.1 s, a WindowManager window at level 19 over the whole display and one at level 14 over its top 128 pt, both gone 0.5 s after it closed; at idle WindowManager shows only its desktop-level window, and no notification marked the change (ADR-FURL-2026-11-13-001).
25. **Accessibility frames NookBar's items as their buttons.** In smoke, the 1 pt dividers and 0 pt extensions read 3 and 2 pt wide (11 pt for a divider with its line), up to 7 pt right of their windows, which AppKit gives as the length plus 16 pt. Hence slice 5's drops on NookBar's own items use AppKit's frames.
26. **A divider that just fills the room calls up macOS's overflow button.** In G10, a Hidden divider sized to the room left between the Hidden extension and the app menus, less 8 pt, was dropped in all four apps measured, and MenuBarAgent drew a chevron button of 18 pt in its place, while pairs at 1080 or 1200 pt hid the item on their left with nothing drawn instead. Hence a collapsed pair keeps its working length and never shrinks to fit the room.
27. **Items slide across the bar while the pairs grow.** In G10 the helper's item left of the pairs moved through the middle of the bar during the 220 ms spring of HIDE-27, from x 1908 to 1840 and 1030 in Xcode, before it left view: macOS drops a long item that no longer fits, and the items on its left come back until the next one pushes them. These are the jumping items the owner saw on 2026-11-09; the owner kept the spring.
28. **A full-screen Space looks like no room for a moment.** On 2026-11-09 NookBar logged "The menu bar has no room for NookBar's icon" for 0 to 3 s at a time; each time the owner had just switched to a full-screen app's Space (the Dock logged the Space change 14 ms after NookBar's line, and the next change back with "has room again"): the icon's window stops being drawn before the Window Server takes the main menu bar off screen. Hence NookBar looks again a second later before it says the icon has no room.
29. **A key panel that does not activate still makes `NSApp.isActive` true.** In slice 7's hotkey bench on 2026-11-09, Quick Search's non-activating panel became key while another app stayed frontmost (`NSWorkspace.frontmostApplication`) and no `didBecomeActiveNotification` was posted, yet `NSApp.isActive` read true. Hence SEARCH-01's check reads the frontmost app.
30. **A new display link's first frame comes late.** In the same bench, a display link started for a change of the zones gave its first frame 16 to 32 ms later, and some changes none until the 30 Hz timer stepped in at 35 to 42 ms, so with the first frame only marking the spring's start a Hidden shortcut took 43.6 ms at p95, over SEARCH-08's 40 ms. Hence HIDE-27's spring writes its first step as the change starts (4.2 ms at p95).
31. **macOS moves NookBar's windows after their lengths, one after another.** In slice 6's T10 on 2026-11-09, 20 to 80 ms after a spring's last step AppKit still showed the hidden divider at its lined width with its line, 22 to 45 pt short of its place, and the hidden extension 4 to 5 pt from it on the wrong side; when an item right of the icon changed width, the icon's window moved before the pair's and read 4 pt left of the hidden extension; four such readings in 40 ms each said "out of order". The check 300 ms after a change also outlived a second click that came before it and ran during the next spring (logged 26 and 42 ms after the click), so the windows that moved after that spring were judged too. Hence HIDE-23's second look and settled checks, and HIDE-10's line once the change is checked. macOS's « overflow chevron that the owner saw mid-bar during the spring is not explained by this: G10 measured it only for a divider that just fills the room (finding 26).
32. **A grouped Form keys its rows across a whole section.** On macOS 27.2, two `ForEach` in one section of a grouped `Form` whose rows share an identity draw one row's content in both places and lose the other: Settings › Menu Bar keyed the zones' notices and the arrangement's by their places, 0, 1 and on, and on 2026-11-09 the owner saw "no room" above and below the click hint, then the mouse-in-use notice twice and the narrower-display one gone. A standalone SwiftUI program showed the same at the first render. Hence one row identity per kind of notice, distinct across the two lists (SPEC-FURL-2026-11-13-002).
33. **macOS lists an app only when it is missing.** On 2026-11-16, after Debug builds moved to the Apple Development identity, System Settings still listed NookBar on in both Accessibility and Screen Recording, with the code requirement of the old self-signed build, so macOS did not allow the new build. universalAccessAuthWarn, which shows Accessibility's alert, adds an app switched off only when its bundle ID is missing from `TCCAccessCopyInformation`, so Allow… changed nothing; once the rows were removed (System Settings, then `tccutil reset All`), every later Allow… only opened System Settings, and the owner had to find NookBar.app among about 60 copies Launch Services knows. Dragging an app into a list records the requirement of the bundle dragged. Hence PERM-01's ask on every press and PERM-11's helper (SPEC-FURL-2026-11-16-001).
34. **macOS does not tell a running app that its privacy row was removed.** On 2026-11-16 the owner removed NookBar's Accessibility and Screen Recording rows with − while NookBar ran. NookBar read both as allowed at three activations afterwards and until it restarted, which then read them revoked at once; switching Accessibility's row off is seen at once (slice 3). On macOS 27.2 the answers stay inside each process. HIServices keeps `AXIsProcessTrusted`'s answer until the distributed notification `com.apple.accessibility.api`, which only System Settings' Privacy & Security posts on this Mac, and only when a switch changes (owner's check of 2026-11-18, 23:18:11 and 23:18:22); removing the row does not post it (23:19:56), although tccd records the deletion and posts `com.apple.TCC.kTCCServiceAccessibility.authorization.changed`, which clears only libTCC's own cache. So a switch turned off reaches NookBar's Accessibility check within a second, and a removed row only after a restart. Screen Recording holds on harder: NookBar's `CGPreflightScreenCaptureAccess` asked tccd nothing after a switch was turned off either, although tccd posted its change notification (23:02:31), and SkyLight keeps the answer of a process's first `CGRequestScreenCaptureAccess` for the life of the process. NookBarScanner keeps its own answer, and the apps it already read keep answering it, so PERM-03 does not see it either; an app it never read refuses it, which a scan records as `refused`. Only a process that starts afterwards reads the truth, hence PERM-11's read-as-allowed helper with Restart NookBar (SPEC-FURL-2026-11-18-007).
35. **A reading taken under Mission Control holds none of NookBar's items.** In the owner check of 2026-11-16 on the LG display, the owner opened Mission Control with a three- or four-finger swipe to switch windows 43 times in an hour, mostly for 1 to 3 s. Readings taken meanwhile held 3 to 5 system items from 1 or 2 apps and none of NookBar's (`Scan arranged: 3 items from 1 of 47 apps … 0 NookBar's … ownItemsMissing`), so every Settings drop whose reading after its drag fell under Mission Control ended `controls-missing` or `not-reached` and marked the layout unsettled, and a profile switch was refused `controls-missing`. Mission Control leaves the main menu bar window on screen, yet NookBar's icon stops being drawn under it: of the 42 "no room" lines of that hour, 41 fell in a Mission Control span and the 42nd 0.5 s after one closed, and every span of 1 s or more gave one; WindowManager's windows go up to 0.5 s after Mission Control closes, and the icon is drawn again only around then. Hence HIDE-24's wait before a run trusts a reading (SPEC-FURL-2026-11-18-006) and HIDE-23's icon that counts as covered, not out of room, while Mission Control is open (SPEC-FURL-2026-11-13-002).
36. **On macOS 27.2 Siri AI draws Spotlight.** ⌘-Space on 2026-11-16 showed a window of `/System/Applications/Siri AI.app` (bundle `com.apple.campo`, owner name `Siri`) at layer 23, first at 2500 × 1410 and then as the 640 × 57 field centred on the display; no Spotlight process runs. With Spotlight closed, Siri AI keeps that window off screen at alpha 0 beside a layer-0 window of 500 × 500. A check for windows of `com.apple.Spotlight` never fired, so a profile switch ran with the field open. Hence HIDE-24's rule for Siri AI's layer-23 window, the old one kept for macOS 26 (SPEC-FURL-2026-11-18-006).
37. **macOS moves NookBar's windows between displays with no display change.** On 2026-11-19, with the 2560 pt LG as the main display and the 1512 pt built-in display with its notch right of it, Control Center moved NookBar's status item windows to the menu bar of whichever display the owner used, and no `didChangeScreenParametersNotification` came. The lengths set for one display then sat on the other: a collapse from the LG with the built-in display's 637 pt left the Hidden pair's left item drawn (`(click) from display 1 of 2; collapsed length 637 pt on a 1512 pt main display`, 11:14:25.920, then `its left item is still drawn`, 11:14:26.258), the LG's 1080 pt on the built-in display read out of order and showed every zone (11:22:34.428 and 11:24:48.441, the windows overlapping), and a drop of the LG's length on the built-in display lowered the built-in display's length for the session (`collapsed length 1080 pt on a 2560 pt main display` from display 2 at 11:24:55.224, then `collapsing with 573 pt from now`). SPEC-FURL-2026-11-19-003 makes the lengths follow the display the windows are on (HIDE-31) and sends the zones back to the user's choice once the items are right again (HIDE-23).
38. **One set of lengths cannot hide both displays' bars, an uneven pair can.** G11 measured both menu bars on 2026-11-20, each display in use in turn (SPEC-FURL-2026-11-19-005). Each display's bar lays out NookBar's one set of lengths in its own room. The built-in bar keeps a single long item up to at least 1100 pt, out of view, but drops a pair once both its items pass about 700 pt (750/750 and 1080/1080 dropped, 700/700 kept), so a pair hides there while one of its items stays under that; the LG hides a pair once its two windows together pass the room between the app menus and the icon, less the windows in it: with menus to x 396 and the icon at x 2045, 1649 pt, 750/750 kept the helper's item in view and 800/800 hid it (runs 2 and 3). A 637 pt right item with a 1080 pt left item meets both, with either display in use; with the built-in display in use AppKit then shows the long item dropped, and with the LG in use MenuBarAgent draws its « on the LG's bar, which it never did for 1080/1080. A pair dropped on the bar in use read as not placed. Making a display the one in use took the owner's click on that display (2.8 to 8.2 s): the probe's own key panel or activated window moved nothing, since it has no menu bar of its own, and once the windows went back to the LG within a second. At shown lengths the switch read out of order for at most 28 ms; with NookBar's 1080 pt lengths it read so for 1.1 s, and macOS left the probe's icon among other apps' items, as at 15:04:38 on 2026-11-19, when NookBar repaired its order. Shared lengths of 900 pt and more did the same on the LG.
39. **NookBar's uneven pair hides on both bars, and the built-in bar keeps its long item drawn at its old place.** G11 measured NookBar's own pair on 2026-11-20 (run 6, SPEC-FURL-2026-11-20-001), each display in use in turn. With the LG in use, the 653 pt extension's window sat against the icon and the 1096 pt divider's window was not drawn, so the items on its left were out of view on both bars, with Always hidden empty, holding items, or collapsed alone while Hidden showed. With the built-in display in use, AppKit kept the divider's window drawn at its old place, 1096 pt wide and reaching over the icon (x 3582, the icon at x 3623), and drew no extension; with Always hidden holding items it kept both dividers so. NookBar sets those items aside and read every sample in order. MenuBarAgent drew its « on the LG's bar in every sample with the LG in use, and on no bar with the built-in display in use. Making a display the one in use took the owner's click (2.0 s to the built-in display at shown lengths, 3.1 s back to the LG with the pair collapsed), and the windows read out of order for at most 34 ms, the icon in place on both bars. An earlier run that day stopped at the switch: the windows did not move within 45 s.
40. **macOS 27 lays the status items that do not fit right of the notch out on its left.** On 2026-11-20 the owner kept twelve items in Visible, with Docker Desktop in front on the 1512 pt built-in display, whose notch spans x 3223.5 to 3408.5. A capture of that display's menu bar showed NookBar's icon at about x 3107 and two items at about x 3146 and 3181, left of the notch, and ten items right of it from about x 3495; MenuBarAgent drew its » at about x 3453, with about 45 pt free between the notch and the ». No item sat under the notch, so HIDE-08's overlap rule moved nothing. NookBar now measures the room the icon and the items right of it take, and keeps 48 pt free right of the notch for the » and the margin (`SPEC-FURL-2026-11-20-003`, `ADR-FURL-2026-11-21-003`).

## 8. Decisions

### Owner, 2026-11-03

- **Parity target.** The whole draft spec, with what it never built placed last.
- **Research.** A nine-agent workflow did it: eight area researchers and one adversarial verifier, about 1.85 million tokens.
- **S0 setup.** S0 runs with Accessibility and Screen Recording granted to the Debug build and conflicting menu bar managers quit.
- **Spacing and Compatibility mode.** ADR-FURL-2026-11-03-005 allows BAR-08 and BAR-09 (the spacing keys). HIDE-13 waits for S0.
- **The macOS 27 concealer.** It is tried in S0, is off by default, and is used only if macOS accepts NookBar.

### Owner, 2026-11-06

- **Item identity.** An app's only item is named by its identifier or bundle, several by identifier, description and title, and MenuBarAgent's items are system items (ADR-FURL-2026-11-06-001).
- **Ports.** NookBarCore gets each port in the slice that adds its adapter; values come first (ADR-FURL-2026-11-06-003).
- **Measuring.** `make measure` runs a Release build compiled with `NOOKBAR_MEASURE` on a test data folder, never the shipped build on the real folder (ADR-FURL-2026-11-06-002).
- **Idle CPU (2026-11-07).** PERF-02's budget is 0.3 percent, since AppKit's handling of the system's menu bar updates costs 0.13 to 0.18 percent at idle.

### Owner, 2026-11-07

- **Permissions.** NookBar reads them with checks that never prompt and asks macOS only on Allow…, through one NookBarPlatform adapter; once it asked, Allow… opens System Settings. Each permission joins with its first feature: Location and Bluetooth with slice 9. Since 2026-11-16 each press asks again while the permission is not allowed and opens System Settings with NookBar's drag helper beside it (ADR-FURL-2026-11-16-001, which restates the rest).
- **Parts that wait for their features.** PERM-03's kAXErrorAPIDisabled rule comes with slice 3, PERM-04's dividers and drags with slices 4 and 5, PERM-10 with slice 5, PERM-07's AppleScript part with slice 14.
- **Onboarding.** The welcome window comes back at its step until the user finishes, skips or closes it (ONB-01).
- **Snapshots.** `make snapshots` draws each window as the window server shows it, through ScreenCaptureKit's content of the current process, which needs no permission; a picture it cannot take falls back to `cacheDisplay` and says so.

### Owner, 2026-11-07 and 2026-11-08 (slice 3)

- **Settings › Menu Bar.** Slice 3 adds a read-only Menu Bar section: the items NookBar read, their kinds, NookBarScanner's state, Read Again, HIDE-19's decision with its reasons, and the Accessibility notice. Later slices arrange the zones there.
- **HIDE-19's saving.** Slice 3 decides on every scan and says why; the first saving comes with slice 5, which has an arrangement to save.
- **Seeing a grant (HIDE-30).** NookBar reads Accessibility every second while a window on screen shows it as not allowed, and listens for no undocumented notification.
- **PERM-03 (2026-11-08).** A `kAXErrorAPIDisabled` answer makes NookBarScanner check its trust again; only a failed check changes the permission.
- **Asking the scanner again (2026-11-08).** When NookBar becomes active while its own check says granted and NookBarScanner last said it is not trusted, it scans once: turning NookBar off and on in System Settings, as the scanner's note asks, may change nothing NookBar's own check sees.
- **The Release check (2026-11-08).** `make sign-check CONFIG=Release` checks the Release bundle for Debug-only arguments and for Accessibility calls outside NookBarScanner (ADR-FURL-2026-11-10-003).

### Owner, 2026-11-08 (slice 4)

- **How a zone hides.** Each zone collapses with a pair: its divider and an extension that touches it, either way round, sized for the widest connected display (`HIDE-31`, `ADR-FURL-2026-11-21-003`). One divider per zone left the Hidden zone in view on the 2560 pt display.
- **The extensions stay on.** While its zone shows, an extension is 0 pt long, a 16 pt gap beside its divider; NookBar never turns its own items off or on (finding 19).
- **The length follows the displays.** With one display, the one AppKit puts NookBar's items on. With two or more, both take the widest display's length whichever display holds NookBar's items, so MenuBarAgent draws no « on the widest display's bar; a narrower display's bar may show the items that fit there, and NookBar judges no order or drop of a long pair on that bar (owner, 2026-11-21, `SPEC-FURL-2026-11-21-009`). The uneven pair of `SPEC-FURL-2026-11-20-001` stays for G11's probes.
- **The icon.** NookBar's logo stays the default style, with five symbol styles beside it (HIDE-26).
- **Collapsing at launch.** NookBar collapses back as the user left the zones once AppKit shows its items placed and in order and the launch scan has ended, or, after a launch scan the deadline cut short, its retry, with or without Accessibility (HIDE-17, R9 of SPEC-FURL-2026-11-20-003).
- **An icon without room.** When macOS hides the icon for lack of room, the zones keep their state and Settings › Menu Bar says so, with Show Hidden Items and Hide Items (HIDE-23). The log line gives the icon window's x and the width of its display (SPEC-FURL-2026-11-13-004): on 2026-11-09, with two displays, NookBar said so about 20 times on a bar with room, mostly as its Settings came forward, which an owner check on both displays is to explain (SPEC-FURL-2026-11-13-002).

### Owner, 2026-11-08 (slice 5)

The owner asked for every slice without questions ("e cứ triển khai hết toàn bộ slice để app chạy được ko cần hỏi", "làm hết đi em"), so slice 5 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-08-003 for the owner to answer:
- **The saved layout** is the profile `Everyday` in `profiles.json`, saved only from full readings, the user's Apply and Keep This Layout (ADR-FURL-2026-11-08-003).
- **New items** go to `menuBar.newItemZone` in `settings.json`, Hidden by default, and wait for the next full reading when macOS puts them in a collapsed zone.
- **Drags** come only from one adapter, tagged, with Accessibility, quick and then held; no test or script posts one, and the owner watches the first real ones.
- **HIDE-22** gains Keep This Layout beside Restore.

### Owner, 2026-11-09 (slice 6)

The owner's standing word of 2026-11-08 applies again, so slice 6 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-09-007:
- **The zones fix it waited for** is f398431: G10 found the collapse sound in four apps and the owner kept the spring then (later superseded by `ADR-FURL-2026-11-21-003`).
- **Delegated clicks** come from `EventDragger` after a lease of the item's zone, and the lease ends when the window list shows no menu (ADR-FURL-2026-11-19-002).
- **NookBarScanner reads one thing more**, the front app's menus' right edge, which changed the "one request and one reply" of the first scanner record's Decision but not its Rule (Q15); ADR-FURL-2026-11-10-003 now states both.
- **BAR-15 moves to slice 14**, since NookBarScanner only read until ADR-FURL-2026-11-10-003 let it press (Q1; owner, 2026-11-09).
- **Item pictures** stay in memory, and the bar lists only items with a stable key.

### Owner, 2026-11-09

The owner answered the open questions of slices 4 to 6 with option cards, and asked for one change while trying slice 6:
- **Drags and delegated clicks.** ADR-FURL-2026-11-08-003 and ADR-FURL-2026-11-19-002 are accepted (Q13 of SPEC-FURL-2026-11-08-003, Q12 and Q15 of SPEC-FURL-2026-11-09-007). The first scanner record stayed as it was; ADR-FURL-2026-11-19-002 records the second NookBarScanner call that changed its "one request and one reply", and ADR-FURL-2026-11-10-003 now holds both.
- **Slice 14.** BAR-15 moves there, with ADR-FURL-2026-11-10-003, which supersedes the first scanner record so that NookBarScanner may press, and so does G10's open measure of a MenuBarAgent item left of the pairs, with the concealer.
- **Debug builds post once slice 5's T10 passes.** `make run` and `make run-fresh` then post NookBar's drags and clicks by default; `make smoke`, `make snapshots`, `make measure` and `make watch` keep recording (Q17 of SPEC-FURL-2026-11-08-003).
- **Kept.** A Debug build still runs without `-NookBarDataFolder` (Q11 of SPEC-FURL-2026-11-08-002), `make lock-check` stays out of `make check` and CI, and every other default of slices 5 and 6 stands.
- **Housekeeping.** Slice 7 fixes the optimizer's weak-reference warnings in the Debug snapshot code (Q5 of SPEC-FURL-2026-11-09-003); the four `NSStatusItem VisibleCC` keys that test copies had left in NookBar's real defaults were removed at the owner's word.
- **Settings › Menu Bar.** Arranging items becomes drag and drop between the zones, which the owner asked for while trying slice 6; its own spec follows.

### Owner, 2026-11-09 (slice 8)

The owner's standing word of 2026-11-08 applies again, so slice 8 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-09-010:
- **New Profile** saves the bar as it is and makes it the profile in use; there is no Duplicate, the profile in use cannot be deleted, and names need not differ (Q1 to Q3).
- **The zone for new items** stays one setting for every profile (Q5).
- **A switch's own state** within 100 ms is the requested profile and the plan; Quick Search and the secondary bar keep showing where items are (Q7).
- **Refusals** from the icon's menu or a shortcut open Settings › Profiles; the Focus filter's open no window (Q9).
- **Focus Mode** starts from the profile in use, with a list per profile; one mode at a time; the modes are kept in `settings.json` (Q10, Q11).
- **The lock** moves the bar back once per arrangement read, and the profile's name, symbol, list and lock stay editable (Q12).
- **Widgets** gain Focus Mode; Quick Search's widget action, which slice 7 left out, is a follow-up (Q17).

### Owner, 2026-11-09 (slice 9)

The owner's standing word of 2026-11-08 applies again, so slice 9 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-09-013:
- **Show item** holds the item's zone through a lease; nothing is dragged for a rule (Q1).
- **Baselines.** Apps, power, Wi-Fi and Bluetooth start with a baseline; a time window that holds at launch fires once; the first check of a shell command that exits 0 fires (Q2, Q3); a name lost and back within 10 s is roaming (Q4).
- **The rule log** keeps the rule's ID, not its name (Q6); a change to a rule ends no hold (Q15).
- **Location and Bluetooth** join as the permissions record of 2026-11-07 and the owner's decision of 2026-11-07 say (restated in ADR-FURL-2026-11-16-001), with the Location entitlement and three Info.plist usage descriptions, recorded in ADR-FURL-2026-11-09-002, accepted on 2026-11-10 (Q9, Q11).
- **The shell runner** is tested with a spawner that starts nothing; the real runs, `.zshenv` included, are owner-watched (Q14).

### Owner, 2026-11-10 (slice 10)

The owner's standing word of 2026-11-08 applies again, so slice 10 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-10-001:
- **The notch (HIDE-08).** One switch for every display, off by default; a frame read on the main display is projected onto the notch's display at the same distance from the right edge (Q1); the items that leave NookBar's icon no room right of the notch move, first into Hidden, saved in the profile in use, each moved once a session, a run that does not reach its target tried again up to three runs (R10 of SPEC-FURL-2026-11-20-003; Q2 to Q4; until 2026-11-20 only those that overlapped the notch, `SPEC-FURL-2026-11-20-003`); on a notch display that is the main one, macOS may hide NookBar's icon beside the notch, and then nothing moves (Q13).
- **Displays (HIDE-09).** A display's own zone setting is its auto-collapse choice; the delay, lines, icon, reveal and the notch switch stay shared (Q5); at most 16 records, cleared by Reset All Settings (Q10); a click counts for the display whose menu bar the pointer is on (Q7); a record applies at the launch and after a display change that brings the icon to its display, not when the icon's window only moves (Q6); the collapsed length follows the connected displays and the display AppKit puts NookBar's items on (Q8, `ADR-FURL-2026-11-21-003`); each display has a secondary bar of its own (Q9).

### Owner, 2026-11-10 (slice 11)

The owner's standing word of 2026-11-08, said again on 2026-11-10 ("làm hết các slice 1 lần đi em"), applies, so slice 11 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-10-002:
- **The overlay** covers the Window Server's 33 pt bar on a display with a notch (Q1); a bar set to hide itself gets no overlay (Q2); one that macOS puts in front of the bar is hidden until the next rebuild, logged once a session (Q13). Recorded in ADR-FURL-2026-11-10-001, accepted on 2026-11-10.
- **The look.** Four materials, the overlay taking the bar's light or dark look (Q4); a fixed 4 pt shadow, so the secondary bar keeps its 4 pt gap (Q3); a change fades in 0.25 s, at once with Reduce Motion (Q8).
- **Contrast.** The rules of STYLE-06 above (Q5); the bar's items are white or black as NookBar's icon button draws (Q12); the wallpaper is read from its file, with the limits of STYLE-15 (Q9).
- **Settings.** Use the macOS Look keeps the displays' own styles but turns them off; Reset All Settings erases them (Q6); at most 16 displays' styles, the one edited last first (Q7); item pills and exact capture stay in slice 14 (Q10).

### Owner, 2026-11-10 (slice 12)

The same standing word applies, so slice 12 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-10-003:
- **One router.** AppleScript, Shortcuts, links and Settings › Rules' Run go through `CommandRouter`, which runs only the closed set through existing paths and logs kind, source and result, never a name (ADR-FURL-2026-11-10-002, accepted on 2026-11-10). Run uses the new source `settings` (Q5).
- **Before NookBar is ready.** Up to 16 commands wait until the launch's scan ends, as the Focus filter does; later ones end at once with "not ready" (Q2).
- **AppleScript's answers.** -1728 when no item or profile matches, -10000 for every other refusal, with NookBar's own words (Q1); `list items` gives the names Quick Search lists, left to right (Q3).
- **Toggle.** A link's or a script's toggle takes the icon's click path, which may open the secondary bar when the items do not fit (Q4).
- **Real runs.** AppleScript, Shortcuts and links run for real only while the owner watches (Q6).

### Owner, 2026-11-10 (slice 13)

The same standing word applies, so slice 13 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-10-004:
- **The steppers** start at what macOS uses for each key, clamped, or at 8 and 6 while a key is not set, a suggestion NookBar never writes by itself (Q1); they are whole-number steppers, read again each time the pane shows (Q2).
- **A failed Apply** puts back the values the current host had (Q3). ADR-FURL-2026-11-03-005 already holds the rule, so there is no new record.
- **Real writes** to the global domain happen only in the owner's check (Q4).

### Owner, 2026-11-10 (slice 14)

The same standing word applies, so slice 14 took the recommended defaults and lists each as an `[assumed]` question in SPEC-FURL-2026-11-10-005:
- **RULE-14 waits** for the owner, since it breaks two accepted records; the spec proposes a one-line script with one target app and Automation asked on Allow… (Q1, T11).
- **No concealer** ships until G6 passes for the build that ships (Q2), so G10's open measure waits too (T10); **no Compatibility mode** (Q3) and **no event tap** for a locked profile (Q4).
- **AXPress** is for a left click only; a right click with no room reports it (Q5). ADR-FURL-2026-11-10-003 supersedes the read-only scanner record, as the owner chose on 2026-11-09.
- **Check Icon Changes** is one switch for every icon rule (Q6); **Navigate the Menu Bar** uses Quick Search's panel and items (Q7); **pills** sit 2 pt out from their item and redraw 300 ms after the zones settle (Q8).
- **Real presses, pictures and key navigation** are the owner's check (Q9, T9).

### Owner, 2026-11-10

The owner answered slice 14's open points and the three proposed records with option cards:
- **Three records accepted** ("Chấp nhận cả ba"): ADR-FURL-2026-11-09-002 (rule sources, holds, Location and Bluetooth), ADR-FURL-2026-11-10-001 (the style painted behind the Window Server's menu bar) and ADR-FURL-2026-11-10-002 (one router for outside commands).
- **RULE-14 as proposed** ("Làm theo đề xuất", Q1 of SPEC-FURL-2026-11-10-005): a one-line script, so ADR-FURL-2026-10-22-006 holds; one target app named in the rule; Automation becomes a permission of `SystemPermissions`, asked with `AEDeterminePermissionToAutomateTarget` only when the user presses Allow…, so the permissions record of 2026-11-07 holds (ADR-FURL-2026-11-16-001 since 2026-11-16); the check runs in the background only once the target app allows it. A new decision record holds the choice (ADR-FURL-2026-11-10-004). Two risks stay: a script can still send events to another app than the one it names, and scripting additions the user installed load into it.
- **The concealer waits for G6** ("Đo G6 trong lượt kiểm tay", Q2): `make probes PROBE=G6-activate` runs in the owner's check of slices 4 to 14, and the concealer (HIDE-20, HIDE-21, PROF-10) follows only if G6 passes there.
- **No Compatibility mode and no event tap** ("Giữ không làm", Q3, Q4): HIDE-13 and the locked profile's event tap stay out.
- **Pills as they are** ("Giữ như hiện tại"): a pill behind every visible item with a stable name, Apple's items and NookBar's own included.
- **Every other default of slices 9 to 14 stays** ("Giữ hết").

### Owner, 2026-11-10 (RULE-14)

The owner's standing word of 2026-11-08 applies, so SPEC-FURL-2026-11-10-006 took the recommended defaults and lists each as an `[assumed]` question:
- **The entitlement and the usage description** come with the owner's choice, as PERM-07 says, recorded in ADR-FURL-2026-11-10-004 (Q1).
- **Automation shows on the rule's row** with Allow…, not as a row of Settings › Permissions, since macOS answers for each app (Q2); it keeps no record in `settings.json` (Q9).
- **A script that returns no value** counts as false, and the result is read only from the wrapper's exit status, so the log does not tell false from a script's error (Q3, Q4).
- **A change of the app alone** waits for Approve… (Q6); Allow… while the app is not running says to open it first (Q7); coming back to NookBar checks at once a rule whose app was allowed meanwhile (Q8).
- **The wrapper and the real prompt** first run in the owner's check (Q5).

### Owner, 2026-11-16 (`SPEC-FURL-2026-11-16-005` supersedes `SPEC-FURL-2026-11-16-002`)

The owner confirmed (`SPEC-FURL-2026-11-16-005`, amended by `ADR-FURL-2026-11-21-003`):
- **Instant zone transitions (`HIDE-27`).** Drop the 220 ms divider spring (`animated: false` in `ZonesController.move`) so opening/closing zones no longer slides `1080 pt` dividers and hidden icons across the middle of the menu bar while keeping the 300 ms `settleTime` window before `ControlCheck` and `HIDE-10`.
- **Reject `HIDE-20` (`MenuBarClientCore`).** After populating `allowedSystemItems` (`0...8` `[NSNumber]` via `Zones.allowedRawValues(from:)`) in Debug `ProbeConcealer`, empirical `G6-activate` on macOS 27.2 (`26B123`) still hid Spotlight (`com.apple.MenuBarAgent`), so AppKit dividers (`HIDE-31`) stay the sole shipping mechanism and `ProbeConcealer` stays Debug-only test evidence.
- **Complete-bar compact Always hidden, default-ON multi-display reveal, all-zone order, launch hardening.** Require complete on-screen readings (`!zonesCollapsed`, `hasAlwaysHiddenOccupants`) before compacting Always hidden, enable `PointerReveal` across all displays out to `menusEnd + 4` with scroll-down collapse and decoupled `ScrollGate`, unify intra-zone order and interleaved chips across all 3 zones, sequence `OwnItemsController.start()` before launch scan, watch `userDrag` while locked (`PROF-06`), finish launch captures before collapsing (`finishPendingCapture`), detect third-party popovers (`MenuBarWindowsFilter`), gate Quick Search left/right arrows on empty query, and settle pills only on `.changed` (`ZoneEvent.shouldSettleStyle`).

### Owner, 2026-11-17 (`SPEC-FURL-2026-11-17-002`, `SPEC-FURL-2026-11-17-005`, `SPEC-FURL-2026-11-17-007` / `ADR-FURL-2026-11-21-003`)

The owner approved options `A1` and `A2` (`SPEC-FURL-2026-11-17-002`, active rules carried into `ADR-FURL-2026-11-21-003`, pass-1 timing and drop clearance updated by `SPEC-FURL-2026-11-17-007`):
- **AppKit `NSDraggingSource` chip drags (`SETT-01`, `SPEC-FURL-2026-11-17-001.R4/.R5` updated):** Replace SwiftUI `.onDrag` inside `ZoneWellsView`'s horizontal `ScrollView` with `WellDragSourceOverlay` (`>= 2.5 pt` drag start, `>= 28 × 24 pt` non-layout-expanding overlay hit target, cached `WellPictureImageCache` previews, guaranteed `WellDragSession.clear()`, preserved tooltips and scroll/right-click forwarding) and anchor transient `.running`/`.switching` progress + `Stop` below the three strips so chip rows never jump vertically under the pointer.
- **Smooth `.arranging` spring, dwell-stabilized `.snappy` drags & rightward anchor clearance (`HIDE-01`, `HIDE-25`, `HIDE-27`, `HIDE-29`):** Batch UI drops over `900 ms` (`editQuiet`), hold zones open for `450 ms` (`arrangeCloseDelay`) via cancellable `zoneRelease`, and animate `.arranging` zone transitions via `LengthAnimation` (`SpringCurve.dividers`), keeping click/hover/scroll/lease transitions instant in 1 frame; `SPEC-FURL-2026-11-17-007` / `ADR-FURL-2026-11-21-003` balances pass-1 and first-attempt `ControlRepair` `DragPace.snappy` drags at `470 ms` (`25 ms` settle, `180 ms` initial `⌘` hold, `16 × 10 ms` sweep, `80 ms` dwell at `end` before release, `25 ms` post-release settle) with `firstPassLandingLimit = 900 ms` and `.held` fallback at `960 ms` (`100 ms` target dwell + `30 ms` post-release settle), clears rightward drops `25%` into the next non-zone item (`>= 8 pt`), and accepts intervening `.system`/locked/non-control `.own` items in `ItemDrag.landed` while keeping every divider/extension pair adjacent.

### Owner, 2026-11-17 (`SPEC-FURL-2026-11-17-003` / `ADR-FURL-2026-11-17-003`)

The owner approved options `A1` and `A2` (`SPEC-FURL-2026-11-17-003`, `ADR-FURL-2026-11-17-003`):
- **1:1 Retina scaling & shared vertical Menubar crop (`BAR-02`, `SETT-01`):** Record `pointScale` on `ItemPicture`, crop tall (`> 24 * scale` px) transparent `Menubar` captures across one shared vertical ink band (`alpha >= 8`, `>= 2 * scale` margin, `>= 24 * scale` height) preserving horizontal baseline alignment across icons and clocks, upgrade `WellChipLayout.trackContentHeight` to `26 pt` (`fallbackSquare = 22 pt`), and keep exact `1:1` native `pointScale` dimensions in both chips and drag previews.
- **Indigo zone strips, trailing `Visible` alignment & locked tail blocking (`HIDE-01`, `HIDE-07`):** Upgrade `ZoneWell` strips to `46 pt` translucent indigo gradient pills, compact `New items` badges, and frameless template-aware fallback icons; align `Visible` trailing with `.defaultScrollAnchor(.trailing)` and push `Visible`'s `New items` right before macOS's trailing locked tail while keeping `Hidden`/`Always Hidden` leading; render `.system` and `.locked` (`LockedItems`) chips at `48%` opacity without padlock badges, omit drag sources/menus, and return `.forbidden` / reject drops inside or after the trailing locked region (`WellDropTarget.isOverLockedTail`, `ZoneWellsModel.trailingLockedStart`).

### From the research

The owner may change any of these. Each slice spec restates the ones it relies on.

**Shared foundations**
- **Event tag.** 0x4E4F4F4B, ASCII "NOOK" (HIDE-29).
- **Item identity.** HIDE-18 defines the one item identity; PROF-01, SEARCH-06, SEARCH-09 and the rules use it.
- **Storage.** `profiles.json` holds arrangements; `layout.json` holds spacers, groups and widgets; `settings.json` holds the unsettled and return-to state (HIDE-22, PROF-11).
- **Windows.**
  - The secondary bar is a `.floating` non-activating panel whose top edge sits below the style's shadow (STYLE-04).
  - Quick Search is a non-activating key panel.
  - Opening either one closes the other.
- **When a zone closes.**
  - A lease (RULE-09) or a delegated click (BAR-13) keeps a zone open, and auto-collapse (HIDE-04) waits for both.
  - A collapse the user asks for ends the leases.
- **Hotkeys.** One hotkey registrar exists (SEARCH-05). Other areas declare the actions it binds: hiding NookBar's icon, Focus Mode, Always hidden, widgets, profiles and navigation.
- **Displays (HIDE-09).** One physical in-bar state, with per-display records and a per-display secondary bar.
- **Debug-only test hooks.** Debug builds may redirect the data folder and run a self-test mode, so that `make smoke` can check crash recovery without touching real data. Release builds have neither.

**Secondary bar and spacing**
- **Item pictures.** Auto-enabled once Screen Recording is granted unless explicitly turned off by the user (`ADR-FURL-2026-11-17-001`); never prompts by itself.
- **Spacers.** 8, 16, 24 and 32 pt.
- **Spacing keys.** Written for the current host only. Reset all settings leaves spacing alone.
- **macOS 27 status items.** The expanded status item interface is used behind availability checks.

**Quick Search and shortcuts**
- **Keyboard navigation (SEARCH-07).** NookBar's own navigation mode, planned last.
- **Latency (SEARCH-08).** p95 at most 40 ms over 30 synthetic events in smoke.
- **Activation.** Quick Search does not activate NookBar: the frontmost app stays (finding 29).
- **Pointer reveal (HIDE-03).** Hover, click and scroll are on by default (preserving saved `false`), span all displays out to `menusEnd + 4`, and isolate `ScrollGate` from hover dwell.
- **Hiding the icon (HIDE-11).** By its length, never `isVisible`; only while its shortcut works.
- **Conflicts.** A duplicate shortcut is refused, naming the action that has it.
- **Defaults.** Only Quick Search has a default shortcut.

**Rules**
- **Idle cost (RULE-01).** A measured threshold.
- **AppleScript trigger (RULE-14).** It needs its own decision record (an `osascript` child process) and comes last: ADR-FURL-2026-11-10-004.
- **Icon changes (RULE-08).** Opt-in screenshot checks come first.
- **Rule log.** It keeps structured entries without titles.
- **Keychain.** Agents never run the real Keychain adapter.

**Profiles**
- **Switch speed (PROF-02).** Split in two: a logical switch within 100 ms on fakes, and a physical switch that reports its progress and its measured cost.
- **No Accessibility.** A switch is refused with a notice.
- **Locked profiles (PROF-06) and manual bar drag sync.** NookBar watches menu-bar drags across both locked and unlocked profiles (`ScanTrigger.userDrag`, plus a coalesced `350 ms` follow-up or temporary `.alwaysHidden` lease through `UserDragSync`), moving dragged items back when locked and updating `Settings › Menu Bar` and active unlocked layouts. Swallowing the drag needs an event tap, Input Monitoring and its own decision.
- **Focus Mode and Clean Setup.** The Focus Mode allowlist is per profile. Clean Setup returns to the profile that was active before it.
- **Order.** Order applies inside all three zones (`Visible`, `Hidden`, `Always hidden`).

**Styling**
- **Memory (STYLE-07).** Its 15 MB is the footprint the overlays add.
- **Wallpaper.** Reading it skips protected folders.
- **Pills.** They come last.

**Automation**
- **URL scheme.** Only `nookbar://` is registered.
- **Further commands.** AUTO-04 to AUTO-07 cover what the draft built beyond AUTO-01 to AUTO-03.
- **No off switch.** There is no switch for outside commands, because they cannot touch shell rules (AUTO-06).
- **Dictionary terms.** sdef terms stay in English.

## 9. Open points for the slice specs

The adversarial check left these to the slice that builds each requirement:
- **Bundled requirements to split:** HIDE-01, HIDE-03, HIDE-16, HIDE-18, HIDE-30, BAR-03, BAR-13, SEARCH-03, SEARCH-05, SEARCH-07, SEARCH-10, RULE-10 to RULE-12, RULE-17, PROF-04, PROF-06, STYLE-07, STYLE-10, AUTO-01, AUTO-04 and AUTO-06.
- **Open values to fix as numbers:**
  - HIDE-24's Mission Control and Spotlight heuristics (done in slice 5);
  - the frame rates of HIDE-27 and BAR-12;
  - STYLE-02's material mapping and STYLE-04's shadow;
  - RULE-17's log limit and PROF-04's key limits;
  - SEARCH-05's reserved combinations (done in slice 7);
  - RULE-01's CPU threshold.
- **Examples to replace.** Some examples only the owner can run, and some negatives are not real negatives (HIDE-02, HIDE-09, HIDE-17). Replace them with checks a command can run once S0 reports.
- **MUSTs that waited for S0.** HIDE-16, HIDE-17, HIDE-25, PROF-07 and BAR-03 could not be seen failing before S0, because their failing check needed hardware behaviour that S0 has since shown (G2, G4, G5); their slices now write those checks first.
- **Conditional requirements.** BAR-15 and AUTO-07 hold only under a condition. Each slice decides them as a requirement or a decision record.
- **Done in slice 1 (2026-11-06).** Split: HIDE-01 (HIDE-32), HIDE-18 (HIDE-33), RULE-17 (RULE-18), and AUTO-04 with AUTO-06 (AUTO-08). Fixed: RULE-17's limit at 200 rules, HIDE-19's settle time at 25 s, PERF-01's allowance at 10 percent.
- **Done in slice 2 (2026-11-07).** PERM-02's states for Accessibility and Screen Recording (revoked added, restricted with Location); PERM-03, PERM-04, PERM-05, PERM-07, PERM-08 and PERM-10 marked with the slice of each part; SCAN-06's slice 2 state; ONB-01's return at its step; ONB-04's measure builds; SETT-04 keeping the welcome and the permission history.
- **Done in slice 3 (2026-11-08).** SCAN-02's outcomes and deadline per read, SCAN-04's outcomes and apps, SCAN-06's state from one grant, SCAN-07's identifier, SCAN-08's observing and settle scan, PERM-03's recheck, HIDE-19's decision without saving, HIDE-30's reads while a window shows the notice, HIDE-33's icon identifier with BAR-16's, PERF-06's report, DIAG-01's slice 3 lines; finding 6 answered for NSWorkspace launch notifications and the scanner's grant.
- **Done in slice 4 (2026-11-08).** Split: HIDE-16 (HIDE-34). Fixed: HIDE-27's frame rate (the display's refresh, 60 to 120 frames per second, with a 30 Hz timer when the display link is quiet). Replaced with checks a command runs: HIDE-02's and HIDE-17's examples. Written first: HIDE-16's and HIDE-17's checks (`TerminationSignalTests`, `ZonesControllerTests`, `make smoke`).
- **Done in slice 5 (2026-11-08).** Fixed: HIDE-24's numbers (a Dock window above level 20 over 90 % of a display, a Spotlight window, 1 s after a Space change, 2 s of waiting for a menu or the mouse). Written first: HIDE-25's and HIDE-34's drag checks (`EventDraggerTests`). Sharpened: HIDE-07 and HIDE-19 for full readings, HIDE-22 with Keep This Layout, PERM-10 built, PROF-01's Everyday made by slice 5.
- **Done in slice 6 (2026-11-09).** Split: BAR-03 and BAR-13. Fixed: BAR-12's frame rate (AppKit's animator at the display's refresh), HIDE-06's margin (8 pt) and wait for NookBarScanner (300 ms), BAR-13's reads (every 200 ms, closed after two). Decided: BAR-15 moves to slice 14 (Q1 of SPEC-FURL-2026-11-09-007; owner, 2026-11-09). Written first: BAR-03's and BAR-13's checks (`ClickDelegatorTests`, `MenuWatchTests`, `EventDraggerTests`).
- **Done in slice 7 (2026-11-09).** Split: HIDE-03 (hover, click and scroll). Fixed: SEARCH-05's ten reserved combinations, HIDE-03's delay (100 ms to 2 s) and scroll gate (400 ms), SEARCH-08's end points. Moved: SEARCH-09 to slice 8. Replaced: SEARCH-02's negative example, HIDE-11's isVisible examples. Written first: SEARCH-08's bench (`make smoke` step 16) and SEARCH-10's -9878 check (`CarbonHotkeysTests`).
- **Done in slice 9 (2026-11-09).** Sharpened: RULE-01 (the threshold, the sources), RULE-02 to RULE-07 (baselines, roaming, the first check), RULE-09 (holds of zones, their four ends), RULE-10 (the entry), RULE-11 (names), RULE-12 (the spawn), RULE-13 (the links), RULE-15 (waiting and not found), RULE-16, RULE-18 (rules kept as written), PERM-02, PERM-05, PERM-08, SETT-01, SETT-02. Written first: the engine's events (`RuleEngineTests`), the holds (`RevealLeasesTests`, `RulesControllerTests`), the approvals and the runner on fakes (`CommandApprovalsTests`, `ShellCommandRunnerTests`), the boundaries (`RuleBoundaryTests`) and smoke step 18.
- **Done in slice 8 (2026-11-09).** Sharpened: PROF-01 (the rest of the profile, the file's schema version, Everyday while none is in use, 50 at most), PROF-02 (the state within 100 ms, the sources), PROF-03 (the filter with no profile, the stored return), PROF-04 (the envelope, missing fields, an empty file), PROF-05, PROF-06 (what the lock refuses, the move back once per arrangement), PROF-07 (Stop), PROF-09, PROF-11, HIDE-14, HIDE-15, SEARCH-05, SEARCH-09, BAR-11. Fixed: 20 SF Symbols, 500 keys in a Focus Mode list. Written first: the switch's 100 ms on fakes (`ProfileSwitchTests`), the lock's move back (`ProfileLockTests`), the modes (`ProfileModeTests`), the import's checks (`ProfileTransferTests`), smoke step 17 and the Release check of the Focus filter's metadata.
- **Done in slice 10 (2026-11-10).** Replaced: HIDE-09's examples, with checks a command runs. Sharpened: HIDE-08 (the switch, Visible, the projection, the run, what holds it), HIDE-09 (the records, the triggering display, a display change, one physical state, a bar per display), DIAG-01's displays line. Written first: the geometry (`MenuBarGeometryTests`), the notch (`NotchCheckTests`, `NotchRunTests`), the records (`DisplayRecordsTests`, `DisplayZonesTests`, `DisplaysSectionTests`), the bars and clicks per display (`SecondaryBarControllerTests`, `ShortcutAnchorTests`) and smoke's steps 11 and 19.
- **Done in slice 11 (2026-11-10).** Fixed: STYLE-02's materials, STYLE-04's shadow (4 pt), STYLE-11's height rule, STYLE-15's limits (256 px thumbnails, 64 MB, 100 megapixels, 2 s). Replaced: STYLE-06's first example and STYLE-10's negative one. Sharpened: STYLE-07 (`make measure`), STYLE-12 (a bar that hides itself). Written first: the overlays (`StyleControllerTests`, `StyleOverlayTests`, `StyleTransitionTests`), their order and presence (`MenuBarPresenceTests`), the contrast and the wallpaper (`StyleContrastTests`, `WallpaperFitTests`, `WallpaperSamplerTests`) and smoke step 20.
- **Done in slice 12 (2026-11-10).** Built: AUTO-01 to AUTO-07 through one router in NookBarUI, which holds commands that come before the launch's scan ends. Sharpened: AUTO-06 (16 held commands, a new profile request source that opens no window), AUTO-07 (the item entity's ID is the item's key, and no item is offered while one is known only by its place). Moved: AUTO's smoke checks to the owner, since no command runs real AppleScript, Shortcuts or links; `make sign-check CONFIG=Release` checks the URL scheme, AppleScript's keys, the sdef against its DTD and the App Intents metadata.
- **Done in slice 14 (2026-11-10).** Built: BAR-15 through ADR-FURL-2026-11-10-003, RULE-08, STYLE-09, STYLE-16 and SEARCH-07, rewritten for Quick Search's panel. Decided, not built: RULE-14 and PERM-07's AppleScript part (the owner's, Q1), the concealer with HIDE-20, HIDE-21's private calls and PROF-10 (G6 partly, Q2), HIDE-13 (Q3) and PROF-06's event tap (Q4). Written first: the press (`ItemPressTests`, `ClickDelegatorTests`, `ScannerClientTests`), the icon checks (`IconHashTests`, `IconCheckTests`, `MenuBarCaptureTests`), navigation (`NavigationModeTests`) and the pills (`StyleGeometryTests`, `StyleControllerTests`, `StyleOverlayTests`).
- **Done for RULE-14 (2026-11-11).** Built: RULE-14 and PERM-07's AppleScript part (SPEC-FURL-2026-11-10-006, ADR-FURL-2026-11-10-004). Sharpened: RULE-14 (one line, one app, the wrapper's exit status, no value is false), PERM-07 (Automation for each app, asked on Allow…, no record in `settings.json`), RULE-16 (the accepted risk). Written first: the trigger and the launch (`AppleScriptRuleTests`), the checks and Allow… (`AppleScriptRulesControllerTests`), Automation's adapter (`AutomationPermissionTests`), the boundaries (`PermissionBoundaryTests`, `RuleBoundaryTests`) and smoke step 18.
- **Done in slice 13 (2026-11-10).** Built: BAR-08 and BAR-09 in Settings › Advanced through one adapter, `SystemSpacingDefaults`. Sharpened: BAR-08 (the current host only, read back, the old values put back on a failure, `NookBar.SystemSpacing` codes 1 and 2), BAR-09 (both host layers, nothing written when nothing is set). Moved: BAR-08's measure check to the owner, since no command writes the real global domain; smoke hashes both keys at both layers before and after its run.
- **Done for the permission helper (2026-11-16).** Changed: PERM-01, whose Allow… asks macOS on every press while the permission is not allowed instead of only the first time (ADR-FURL-2026-11-16-001). Added: PERM-11, the helper beside System Settings, and PERM-12, Restart NookBar for Screen Recording (SPEC-FURL-2026-11-16-001). Finding 33.
- **Done for a row removed while NookBar runs (2026-11-18).** Changed: PERM-11, whose helper also shows, read as allowed, when Open System Settings is pressed for a permission whose row reads Allowed, and PERM-12, whose Restart NookBar that form offers for both permissions (SPEC-FURL-2026-11-18-007). Finding 34.
- **Finding the icon's display.** HIDE-05, HIDE-06 and HIDE-09 use "the display that shows NookBar's icon". The window of the icon's button reports its frame and screen once AppKit has placed it (finding 18); slice 4 takes the icon's screen as the main display. Slice 10 keys it by UUID and looks again 1 s after a display change; a click counts for the display whose menu bar the pointer is on, since whether the icon's window moves to the display clicked is not measured (Q7 of SPEC-FURL-2026-11-10-001).

## 10. Slices

Each slice is one spec in the plans folder, with tests written first, `make check`, and `make smoke` and `make snapshots` where the slice touches them. The order follows the dependencies:

0. **S0, feasibility spike** (G1 to G9; the owner's grants, conflicting menu bar managers quit).
1. **Foundations** (SPEC-FURL-2026-11-06-001).
   - NookBarCore values for every area and the ports this slice implements (ADR-FURL-2026-11-06-003): the identity and the save decision (HIDE-18, HIDE-19's decision), geometry, the zones and the planner (HIDE-32), the event tag (HIDE-29), the commands (AUTO-05, AUTO-08) and the rule model (RULE-17);
   - the store (DATA);
   - logging and diagnostics (DIAG);
   - the Settings sidebar (SETT);
   - `make measure` (PERF-01, PERF-02, PERF-04, PERF-09); PERF-03, PERF-05, PERF-07 and PERF-08 join it with their features, and PERF-06's count with slice 3.
2. **Permissions, onboarding and launch at login** (SPEC-FURL-2026-11-07-001): PERM-01, PERM-02, PERM-06, PERM-08 and PERM-09 for Accessibility and Screen Recording, PERM-03's rechecks, PERM-04's pane, PERM-07's check, ONB-01 to ONB-04, LOGIN-01, LOGIN-02, and DIAG-01's lines for them.
3. **Reading items in NookBarScanner, read-only** (SPEC-FURL-2026-11-08-001): SCAN-01 to SCAN-08, HIDE-19's decision on every scan and saying why, HIDE-30, HIDE-33 with BAR-16's icon identifier, PERF-06, PERM-03's kAXErrorAPIDisabled rule, Settings › Menu Bar, and the Release check of `make sign-check`.
4. **Zones with crash safety** (SPEC-FURL-2026-11-08-002):
   - dividers, clicks and the icon (HIDE-32's zones on dividers, HIDE-02, HIDE-10, HIDE-12, HIDE-26 to HIDE-28, HIDE-31, PERM-04's dividers);
   - auto-collapse (HIDE-04);
   - safe start and quit (HIDE-16, HIDE-17, HIDE-23; HIDE-34 waits for the drags of slice 5 and the concealer of slice 14).
5. **Moving items and saving layouts** (SPEC-FURL-2026-11-08-003): HIDE-01 moves, HIDE-07, HIDE-19's saving, HIDE-22, HIDE-24, HIDE-25, HIDE-29, HIDE-34's drags, PERM-04's drags, PERM-10, and PROF-01's first profile.
6. **Secondary bar and click delegation** (SPEC-FURL-2026-11-09-007): BAR-01 to BAR-07, BAR-10 to BAR-14, BAR-16, BAR-17, HIDE-05, HIDE-06; BAR-15 moves to slice 14.
7. **Pointer reveal, shortcuts and Quick Search** (SPEC-FURL-2026-11-09-008): HIDE-03, HIDE-11, SEARCH-01 to SEARCH-06, SEARCH-08, SEARCH-10, SEARCH-11; SEARCH-09 moves to slice 8.
8. **Profiles, Focus Mode, Clean Setup and the Focus filter** (SPEC-FURL-2026-11-09-010): PROF-01 to PROF-07, PROF-09, PROF-11, HIDE-14, HIDE-15, SEARCH-09, Focus Mode's shortcut and BAR-11's Focus Mode widget.
9. **Rules, approvals and leases** (SPEC-FURL-2026-11-09-013): RULE-01 to RULE-07, RULE-09 to RULE-13, RULE-15, RULE-16, RULE-18, PERM-05, and Location and Bluetooth in PERM-02 and PERM-08.
10. **Notch and displays** (SPEC-FURL-2026-11-10-001): HIDE-08, HIDE-09, and finding 4's one geometry function.
11. **Menu bar styling** (SPEC-FURL-2026-11-10-002): STYLE-01 to STYLE-08, STYLE-10 to STYLE-15; STYLE-09 and STYLE-16 stay in slice 14.
12. **Automation** (SPEC-FURL-2026-11-10-003): AUTO-01 to AUTO-07; the router lives in NookBarUI, and real AppleScript, Shortcuts and links are the owner's check.
13. **System-wide spacing** (SPEC-FURL-2026-11-10-004): BAR-08, BAR-09 in Settings › Advanced, per ADR-FURL-2026-11-03-005; the real global domain is written only in the owner's check.
14. **Last** (SPEC-FURL-2026-11-10-005):
    - built: AXPress on an item that has no room (BAR-15), with ADR-FURL-2026-11-10-003, which supersedes the read-only scanner record so that NookBarScanner may press (owner, 2026-11-09); icon-change rules and exact capture (RULE-08, STYLE-16); item pills (STYLE-09); keyboard navigation (SEARCH-07);
    - the AppleScript trigger (RULE-14, PERM-07's AppleScript part), as the owner chose on 2026-11-10: a one-line script, one target app named in the rule, Automation asked through `SystemPermissions` on Allow…, and the check only once the target allows it, built in SPEC-FURL-2026-11-10-006 with ADR-FURL-2026-11-10-004;
    - waiting for G6 in the owner's check of slices 4 to 14: the concealer, if G6 passes for the build that ships and the system items can be allowed (HIDE-20, HIDE-21, PROF-10), and with it G10's open measure of a MenuBarAgent item left of NookBar's divider pairs;
    - not built, as the owner said on 2026-11-10: Compatibility mode, since G10 found the dividers sound (HIDE-13); the profile lock's event tap.

## 11. Parity with the draft

| Draft | Here | Status |
|---|---|---|
| HIDE-01 to HIDE-05, HIDE-07, HIDE-10, HIDE-11, HIDE-14, HIDE-15 | same IDs | carried |
| HIDE-06, HIDE-08, HIDE-12 | same IDs | finished: the draft was partial |
| HIDE-09 | HIDE-09 | finished as one shared state with per-display records |
| HIDE-13 | HIDE-13 | last, after S0 |
| BAR-01 to BAR-05, BAR-07 to BAR-09 | same IDs | carried; BAR-02's capture route rewritten for macOS 27 |
| BAR-06, BAR-10 | same IDs | finished |
| SEARCH-01 to SEARCH-06 | same IDs | carried |
| SEARCH-07 | SEARCH-07 | last: NookBar's own navigation mode |
| SEARCH-08 | SEARCH-08 | finished: measured in smoke |
| RULE-01 | RULE-01 | finished: restated with a measured threshold |
| RULE-02 to RULE-06, RULE-08 to RULE-10 | same IDs | carried |
| RULE-07 | RULE-07, RULE-14 | the shell trigger is carried; the AppleScript trigger is built (SPEC-FURL-2026-11-10-006) |
| PROF-01, PROF-03 to PROF-05 | same IDs | carried |
| PROF-02 | PROF-02, PROF-07 | finished: split into a logical and a physical switch |
| PROF-06 | PROF-06 | finished: drags are moved back |
| STYLE-01 to STYLE-06, STYLE-08 | same IDs | carried |
| STYLE-07 | STYLE-07 | finished: measured |
| AUTO-01 to AUTO-03 | same IDs | carried; the sdef fixed |
| B1 URL commands | AUTO-04 | carried |
| B2 shell-command approval | RULE-11 | carried |
| B3 shell runner | RULE-12 | carried |
| B4 crash marker and recovery | HIDE-16, HIDE-17 | finished |
| B5 unreadable files set aside | DATA, RULE-17 | carried |
| B6 NookBarScanner | SCAN-01 to SCAN-08 | finished: budgets restated |
| B7 item identity | HIDE-18, HIDE-19 | finished: no per-item windows on macOS 27 |
| B8 macOS 27 concealer | HIDE-20, HIDE-21 | last, if G6 passes |
| B9 animation | HIDE-27, HIDE-28, BAR-12 | carried |
| B10 onboarding | ONB-01 to ONB-04 | new |
| B11 permissions | PERM-01 to PERM-12 | carried |
| B12 Settings sections | SETT-01 to SETT-05 | carried |
| B13 interface language | the skeleton (SPEC-FURL-2026-11-03-002 R4) | done |
| B14 single copy | the skeleton (SPEC-FURL-2026-11-03-002 R3) | done |
| B15 launch at login | LOGIN-01, LOGIN-02 | carried |
| B16 custom widgets | BAR-11 | carried |
| B17 per-profile and per-item shortcuts | SEARCH-06, SEARCH-09, SEARCH-10 | carried |
| B18 safety state | HIDE-22, HIDE-23 | carried |
| B19 drag safety | HIDE-24, HIDE-25 | carried |
| B20 diagnostics | DIAG-01 to DIAG-06 | carried |
| B21 main menu | the skeleton (SPEC-FURL-2026-11-03-002 R2) | done |
| B22 icon style | HIDE-26 | carried |
| B23 Focus link and automation URLs | RULE-13 | carried |
| Performance budgets (draft section 6) | PERF-01 to PERF-09 | finished: numbers from a measured baseline |
