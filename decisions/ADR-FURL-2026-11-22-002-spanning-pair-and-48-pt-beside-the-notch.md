---
id: ADR-FURL-2026-11-22-002
status: superseded
date: 2026-11-22
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/MenuBarReading.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NotchCheck.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBar/Probes/ProbeGatesPairs.swift", "NookBarKit/Tests/NookBarCoreTests/ControlCheckTests.swift", "NookBarKit/Tests/NookBarCoreTests/DividerLengthTests.swift", "NookBarKit/Tests/NookBarCoreTests/ItemDragTests.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneEventLogTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneFakes.swift", "NookBarKit/Tests/NookBarUITests/ZonesAcrossDisplaysTests.swift", "NookBarKit/Tests/NookBarUITests/ZonesRoomHoldTests.swift", "scripts/smoke.sh", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", ".agents/skills/swift-feature/SKILL.md", "NookBarKit/Tests/NookBarUITests/DisplayZonesTests.swift", "NookBarKit/Sources/NookBarCore/IconHash.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "NookBarKit/Tests/NookBarCoreTests/RoomCheckTests.swift", "NookBarKit/Tests/NookBarCoreTests/DelegatedClickTests.swift", "NookBarKit/Tests/NookBarUITests/SecondaryBarControllerTests.swift"]
supersedes: [ADR-FURL-2026-11-22-001]
superseded-by: ADR-FURL-2026-11-24-002
refs: ["owner option cards 2026-11-22 evening: Chừa 48 pt (Recommended), Sửa luôn (Recommended)", SPEC-FURL-2026-11-22-003, ADR-FURL-2026-11-22-001, ADR-FURL-2026-11-19-002, ADR-FURL-2026-11-10-003, "owner option card 2026-11-22: Probe cặp 700/1200 trước (Recommended), with the promise to switch NookBar to a pair that passes", SPEC-FURL-2026-11-22-002, SPEC-FURL-2026-11-22-001, SPEC-FURL-2026-11-21-009, SPEC-FURL-2026-11-21-001, SPEC-FURL-2026-11-20-003, SPEC-FURL-2026-11-20-001, SPEC-FURL-2026-11-19-005, SPEC-FURL-2026-11-19-003, SPEC-FURL-2026-11-16-005, ADR-FURL-2026-11-21-003, ADR-FURL-2026-11-21-001, ADR-FURL-2026-11-20-001, ADR-FURL-2026-11-20-002, ADR-FURL-2026-11-19-001, G11, HIDE-03, HIDE-05, HIDE-06, HIDE-08, HIDE-09, HIDE-10, HIDE-11, HIDE-18, HIDE-20, HIDE-23, HIDE-31, BAR-03, BAR-04, BAR-15, DIAG-03]
---

# Collapse with a spanning pair on every display, and keep 48 pt beside a notch clear

## Rule

With displays of different widths, collapse each zone with the spanning pair on every display: divider at the widest display's ceiling, extension at the narrowest bar's kept length. Count only kept Always hidden items. Hold Hidden where it fits 48 pt right of a notch; click none within 48 pt of it.

## Context

- **What the owner saw.** On 2026-11-22 at 12:46, Xcode's and a network utility's items, both kept in Hidden, showed on the 1512 pt built-in display's menu bar. Since ADR-FURL-2026-11-21-003 NookBar collapsed every zone with the LG's even 1080/1080 pair on every display, and the built-in bar drops a pair once both its items pass about 700 pt (finding 38). The owner asked for each display to work with its own mechanism ("phải linh động chứ màn nào xài cơ chế màn đó").
- **What G11 measured.** NookBar's items have one set of lengths that every display's bar lays out in its own room, so a mechanism per display can only switch with the display in use. G11 runs 7 and 8 (2026-11-22, SPEC-FURL-2026-11-22-001) measured pairs on both bars, each display in use in turn:
  - 1200/700 and 1200/690, the short item against the icon, hid the probe's item on both bars, with MenuBarAgent's « on neither bar and the icon in place, and NookBar's own check read them in order with either display in use.
  - The uneven 1080/637 pair, used before ADR-FURL-2026-11-21-001, drew the « on the LG's bar with the LG in use.
  - 1080/1080 was dropped by the built-in bar with that display in use, which drew its « there.
  - 1200/680 hid the item but moved the probe's icon in both phases of run 8, though not in run 7; 1200/650 and 1080/1080, measured after it, read the icon moved too, which may only carry that move.
  - Runs 2 and 3 had drawn the « on the LG for pairs totalling about 1600 to 1800 pt (800/800 to 900/900, 1080/637, 1150/637), never for 750/750 or shorter or for 950/950 or longer.
- **The owner's choice, 2026-11-22.** "Probe cặp 700/1200 trước (Recommended)": switch NookBar to a pair that passes. 1200/700 passed with both displays in use.
- **What the owner saw at 18:34.** From 18:34:42 to 18:35:45 on 2026-11-22 the owner clicked « fourteen times on the 1512 pt built-in display, whose notch spans x 3223.5 to 3408.5, and Switchboard's wing covered items. Every click showed Hidden on that bar ("Zones: hidden shown ... (click) from display 2 of 2"), and none opened the secondary bar. Switchboard 0.10.4, installed at 18:30, keeps each wing beside a MacBook's notch within 48 pt (its commit c7fa1d5), the room HIDE-08 keeps clear right of the notch. The room for a click and for the hold kept only 8 pt there (x 3416.5), and a delegated click avoided only the notch itself. The log did not say whether NookBarScanner gave the menus' end for those clicks, so a click without it may also have opened Hidden unjudged.
- **The owner's choice, 2026-11-22 evening.** "Chừa 48 pt (Recommended)": the room for a click and for the hold keeps 48 pt right of a notch. "Sửa luôn (Recommended)": a delegated click keeps clear of the 48 pt beside the notch too. The card named the band beside the notch; that it covers the notch's left side as well is the agent's reading (Q1 of SPEC-FURL-2026-11-22-003), since Switchboard's left wing takes 48 pt too.

## Decision

### 48 pt beside a notch (new)

- **The room (HIDE-05, HIDE-06).** On a display with a notch, the items that a click on the icon, the Show or Hide widget or a pointer gesture would show, a rule's overflow and the hold have room only when their leftmost item, placed at the same distance from that display's right edge as a full reading found it, starts 48 pt (`NotchCheck.clearance`) right of the notch's right edge, as well as 8 pt right of the front app's menus' end. A click without that room opens the secondary bar on that display, and the hold takes the display as having none.
- **A click with no menus' end.** When NookBarScanner gives no menus' end, a click on a display with a notch is judged by the notch alone; on a display without one it opens the zones as before. Without Accessibility or a full reading a click opens the zones as before.
- **The log.** Each such click, unless Always open Secondary Bar is on, writes one line before it opens anything: "Room to show <zones> from display <n> of <m>: leftmost x <x>, needs x <x>", ", notch only" when the notch alone judged it, then ": fits" or ": does not fit"; or "not judged (<reason>)". The line holds numbers and case names only.
- **Delegated clicks (BAR-03, BAR-15).** An item whose frame touches the notch widened by 48 pt on each side counts as under the notch: NookBar reads the bar again as before, then asks NookBarScanner to press a left click's item once, and ends a right click with no room. The icon-change rule captures no such item. Every other condition of ADR-FURL-2026-11-19-002 holds. ADR-FURL-2026-11-10-003 stays accepted: its press already serves a left click whose reading found the item under the notch, which now includes the band.
- **Where the room is not judged.** Without Accessibility or a full reading, and on a rule's overflow with no menus' end, NookBar still shows the zones as before (U3 and Q2 of SPEC-FURL-2026-11-22-003); the log says why for a click.
- **Why 48 pt.** MenuBarAgent's » of 18 pt with its gap and the margin macOS kept beside the notch on 2026-11-20 (finding 40), and Switchboard's wings, 48 pt at most on each side since its commit c7fa1d5. A display without a notch is unchanged.

### The pair (unchanged)

- **Lengths.** With two or more connected displays whose widths differ, to the whole point, both bars collapse a zone with the spanning pair, whichever display holds NookBar's windows:
  - the divider takes the widest display's ceiling in whole points (`DividerLength.ceiling`, 1200 pt for 2560 pt);
  - the extension takes the length the narrowest display's bar keeps, its ceiling rounded down to 10 pt (`DividerLength.kept`, 700 pt for 1512 pt);
  - lengths go by role, never by x order, and when both come out equal the pair is even.
  - Always hidden gets the same pair, unless a complete reading confirms it empty; then it stays 1 pt / 0 pt.
- **One display, an unknown display list, or displays of one width.** Both items take that width's working length (`DividerLength.starting`), as before.
- **Window moves.** With two or more displays a move of NookBar's windows to another display's bar sets no length: the pair does not depend on the display in use. With fewer than two displays known, SPEC-FURL-2026-11-19-003's re-length still sets the lengths for the windows' display before the order or a drop is judged, at most three times in a row; items still out of order then show every zone (HIDE-23).
- **The order check.** `ControlCheck` reads a drawn long item of an uneven collapsed pair as kept at its old place when its window is the set length plus 16 pt, within 2 pt, sits left of the icon and overlaps a neighbour. On a display narrower than the widest such an item is set aside: never a drop, it lowers nothing, and an overlap left once it is out is a real drop. On the widest display it is a real drop. Missing and placing are read first on every frame, the order on every frame but those items, and HIDE-23 applies on every bar.
- **Lowering.** A real drop lowers the width serving the windows' display: the narrowest width while they are on the narrowest display, which lowers the extension, otherwise the widest, which lowers the divider; with one width, both items. Each width lowers at most five times per session.
- **Settings.** The narrower-display notice stays retired.

### Always hidden's items (unchanged)

- A complete reading taken with every zone shown counts these items left of Always hidden's divider:
  - another app's named item that the saved layout of the profile in use keeps in Always hidden, by the item's own key, or by the other key form of the same app (HIDE-18) only when the item's own key is in no zone of that layout;
  - an item NookBar cannot name, a system item, or a locked item;
  - the user's own spacers, groups and widgets.
- NookBar's five control items never count. Without a saved layout, while Focus Mode or Clean Setup is on (a mode moves items without saving them), or while the layout holds no key, every item counts, as before.
- A named item that the saved layout keeps in another zone, or does not know, does not count: Always hidden stays 1 pt / 0 pt, and the item shows while Hidden shows.
- When the saved layout changes, as when NookBar records a reading or the profile in use or a mode changes, Always hidden is counted again on the last reading that counted it.
- While compact Always hidden still shows items it does not count, a click left of NookBar's items does not collapse Hidden, and the room for a click on the icon, a rule's overflow and the room hold counts those items.

### Carried forward from ADR-FURL-2026-11-20-001, unchanged

- **Dwell-stabilized drags** (`EventDragger`, `DragPace`):
  - `.snappy`: 25 ms settle + 180 ms ⌘ hold + 16 × 10 ms sweep + 80 ms `endHold` + 25 ms `afterUp` = 470 ms, 20 tagged events.
  - `.held`: 30 + 300 + 20 × 25 + 100 + 30 = 960 ms, 24 tagged events.
  - Unchanged: `.quick` (30 ms / nil / 20 × 6 ms / nil / nil) and `EventDragger.moves = 20`.
  - Kept: `SyntheticEvent.tag`, `CGPreflightPostEventAccess()`, `mouseInUse` and `releaseHeld()`.
  - `endHold` sits inside `releaseHeld()`'s scope before `.leftMouseUp`; `afterUp` comes after it.
- **Rightward anchor clearance** (`ItemDrag`):
  - When `from < anchor` for `.item` or `.control(.icon)`, and `anchor + 1` is neither a zone divider nor an extension and is at least 8 pt wide (`ownSpans` before scanned frames), the drag ends 0.25 across `span(anchor + 1)`. Otherwise it ends 0.75 across `anchor`.
  - `ItemDrag.landed` keeps every present (divider, extension) pair adjacent, and accepts non-planner items between them: `.system`, `LockedItems`, and NookBar's own spacers, groups and widgets.
- **Bounded landing** (`LayoutController`): `firstPassLandingLimit` is 900 ms after `.snappy` drags (pass 1 and first-try repairs); `landingLimit` is 2500 ms on `.held` retries.
- **Zones:**
  - Each zone collapses with its touching two-item pair, sized as above (HIDE-09, HIDE-10, HIDE-31).
  - NookBar's icon hides by length 0, never by `isVisible` (HIDE-11).
  - Multi-display PointerReveal (`revealOnHover`, `revealOnClick`, `revealOnScroll`) is on by default (HIDE-03).
  - `MenuBarClientCore` stays rejected in shipped builds (HIDE-20); `ProbeConcealer` stays Debug-only.
- **Wells:**
  - AppKit `WellDragSourceOverlay`: `NSDraggingSource`, a 2.5 pt threshold, 28 × 24 pt overlay hit targets, a 64-entry `WellPictureImageCache`, a guaranteed `WellDragSession.clear()` and responder forwarding.
  - `ZoneWells` notices, inline and transient.
  - 900 ms `editQuiet` batching and a 450 ms `arrangeCloseDelay`.
  - `LengthAnimation` (`SpringCurve.dividers`) runs only on `.arranging`; clicks, hover, scroll and leases stay synchronous (`animated: false`).

### Carried forward from ADR-FURL-2026-11-20-002, changed in two sentences

Its rule said "Never hide an item on one display's bar only". That sentence became "The bar of a display not in use" in ADR-FURL-2026-11-21-001 and "The bar of a narrower display" in ADR-FURL-2026-11-21-003. With the spanning pair every bar hides the zones, so it has no counterpart here. NookBar still never places a long item among the Visible items to hide items on one bar only. The room for the hold kept 8 pt beside the notch; it keeps 48 pt here, as above.

- **Hidden held where it fits (HIDE-05).**
  - Settings › Menu Bar's Show Hidden items on a display with room (`menuBar.showsHiddenWithRoom`) is on by default. Off, HIDE-05 works exactly as before.
  - On, NookBar judges the display holding its windows: at the launch's restore; when a check reads its items in order on a display other than at the last such check; one second after a change of the connected displays; on each full reading; and at auto-collapse.
  - On a display with room it holds Hidden shown. On one without, the zones go back to the user's choice. The hold never shows Always hidden, and it never changes `zonesAtQuit` or a display's record.
  - **Room.** With a full reading and the end of the front app's menus, NookBar takes Hidden's leftmost item, or Visible's when Hidden is empty, at the same distance from that display's right edge. The display has room when that item starts 8 pt right of the menus' end and 48 pt right of the notch's right edge (changed). Without a reading, a display without a notch has room and one with a notch has none. A change of the display in use takes that display's answer at once, before any recovery or waiting collapse in the same check, so that they carry it; the answer from a reading follows.
  - **The user's choice wins.** A click or a Settings command that collapses Hidden ends the hold, and stops room checks, until the display in use changes or NookBar launches again. A command that only opens zones, or collapses Always hidden alone, keeps the hold. A return that waits, such as a recovery while the pointer is in the menu bar, takes the hold when it runs; NookBar moves nothing for the room before it.
- **Visible kept right of the notch (HIDE-08).**
  - The setting, Keep items right of the notch (`menuBar.moveFromNotch`, off by default), moves into Hidden the Visible items that leave NookBar's icon no room right of a notch.
  - **How NookBar measures.** The icon and every item right of it take their widths and the gaps the reading shows. A gap across the reading's own notch counts as the reading's median gap. The room left at the right edge counts too.
  - **The room.** That total must fit between the notch's right edge plus 48 pt and the display's right edge. The 48 pt (`NotchCheck.clearance`) is MenuBarAgent's » of 18 pt with its gap, plus the margin macOS kept beside the notch on 2026-11-20.
  - **What moves.** Items with a stable key that are not locked go, from the one next to the icon, until the rest fits. A run that does not reach its target does not count, and an item gets at most three runs a session (R10 of SPEC-FURL-2026-11-20-003); HIDE-08's holds still apply.
- **The secondary bar (BAR-04).** The bar lays its members out in one row. When the row is wider than the display less 8 pt on each side and the bar's padding, the bar takes that width, and the row scrolls sideways, starting at its right end.

## Rejected alternatives

- **The widest display's even pair on every display, with no judging on a narrower bar (ADR-FURL-2026-11-21-003).** The built-in bar dropped the pair, so the Hidden items showed there whichever display was in use, and with that display in use MenuBarAgent drew its « on it.
- **Switching the pair with the display in use (ADR-FURL-2026-11-21-001).** With the uneven 1080/637 pair the LG showed the « for as long as the owner used the built-in bar, and a click there collapsed that bar.
- **1200/680 or 1200/650.** 1200/680 moved G11's icon with either display in use in run 8, and 1200/650, measured after it, read the icon moved too; 1200/700 and 1200/690 kept it in place in both runs.
- **The uneven 1080/637 or 1150/637 pair.** Too short in total: MenuBarAgent drew its « on the LG's bar with the LG in use.
- **One shared even length (FIX-1).** G11 found none that hides on both bars: 700/700 hid the items on the built-in bar only, 750/750 on neither, and 800/800 or longer on the LG only, since the built-in bar drops every pair from 750/750; the LG drew its « for 800/800 to 900/900, and in run 2 macOS moved the icon among other apps' items from 900/900 on (finding 38).
- **A fourth zone whose lengths switch with the display in use** (rejected in ADR-FURL-2026-11-20-002), still rejected.
- **Counting only the keys the saved layout keeps in Always hidden.** An item NookBar cannot name, a system item, a locked item and the user's own items have no key there, yet the user or NookBar put them there; ignoring them would show them whenever Hidden shows (SPEC-FURL-2026-11-16-005 R1).
- **Moving Switchboard's pill out of Always hidden.** Where another app's new item lands is not NookBar's to fix by hand, HIDE-07 places nothing while the layout is unsettled, and the next new item may land there again.
- **Hiding an item on the built-in bar only**, with a long item placed among the Visible items. It leaves a blank gap of 600 pt or more on the LG's bar.
- **Applying HIDE-09's display records when the display in use changes.** The records hold the user's choices, not the room, and they apply only after a change of the connected displays.
- **A room rule from the notch alone.** It is kept only for when there is no reading: a narrow display without a notch may lack room too.
- **Moving only the items left of the notch.** NookBar's icon itself would still sit left of the notch.
- **Assigning the lengths by x order.** Frames can be stale, and C2 measured the swapped order.
- **One lowering counter for both widths.** A single drop would take the LG's pair to about its hiding threshold.
- **Rejected in ADR-FURL-2026-11-17-007, and still rejected:** `.held` from pass 1; more sweep steps alone; hiding the cursor through private Window Server calls.
- **8 pt beside the notch for the room (ADR-FURL-2026-11-22-001).** Hidden's items landed where Switchboard's wing and MenuBarAgent's » sit; on 2026-11-22 at 18:34 the wing covered them.
- **Reading other apps' windows over the bar as part of the notch**, such as Switchboard's layer-27 wing. It would follow a narrower wing, but it needs a window reader for every click and the hold, and a wing's width follows its content; the owner chose the fixed 48 pt.
- **Always open Secondary Bar as the fix.** It opens the bar for every click on the LG too.
- **48 pt on the notch's right only, for delegated clicks.** Switchboard's left wing takes 48 pt too, and macOS 27 lays the items that do not fit right of the notch out on its left (finding 40).
- **Superseding ADR-FURL-2026-11-19-002 as well.** Its click goes only to an item outside the notch; the band adds a condition and leaves that rule true as written.

## Consequences

- With the LG and the built-in display connected, both bars hide the collapsed zones, and G11 found MenuBarAgent's « on neither bar with either display in use.
- A switch of the display in use sets no length, and the log shows no `(relength)` with two displays.
- The log and Copy Diagnostics name both lengths again: "collapsed lengths: divider 1200 pt, extension 700 pt, for displays 1512 to 2560 pt wide".
- A real drop on the LG would lower the divider to 1080 pt, a total of about 1780 pt, where the « may come back; a real drop of the short item on the built-in bar would lower the extension to 630 pt, near the lengths that moved G11's icon. Neither drop was seen in G11.
- A new item of another app left of Always hidden's divider keeps that zone compact and shows while Hidden shows, until the user arranges it or NookBar records the layout with the item there, as it does when it may not drag (HIDE-07).
- Not measured: a switch of the display in use with the spanning pair collapsed, Hidden shown with Always hidden at 1200/700, three or more displays, mirroring, Sidecar, a built-in display other than 1512 pt, and ultrawide displays.
- On the built-in display, a click on « opens the secondary bar whenever Hidden's leftmost item would start within 48 pt right of the notch; with the layout of 2026-11-22, about 620 to 640 pt from the right edge, that is every such click there, and the hold finds no room there either.
- A delegated click on an item within 48 pt beside a notch becomes a press through NookBarScanner after the usual readings, or no room for a right click, and the icon-change rule skips such an item.
- The log names the room of every click that would open zones, so a click that opens them unjudged says why.
- ADR-FURL-2026-11-22-001 becomes `superseded`, and every citation of it moves here. ADR-FURL-2026-11-21-003 and ADR-FURL-2026-11-19-001, whose rules hold every rule of ADR-FURL-2026-11-17-007, read through this restatement as they did through ADR-FURL-2026-11-22-001. ADR-FURL-2026-11-19-002 and ADR-FURL-2026-11-10-003 stay `accepted`.

## Confirmation

- New tests for 48 pt beside a notch (SPEC-FURL-2026-11-22-003): `RoomCheckTests` (the room, a verdict with no menus' end), `SecondaryBarControllerTests` (a click on the built-in display, the hold, the log line) and `DelegatedClickTests` (the band on both sides, the icon rule's frame).
- The owner's check T8 of SPEC-FURL-2026-11-22-003: clicks on « on the built-in display with Switchboard's wing, read in the log.
- New tests: `DividerLengthTests` (the spanning pair, the kept length, G11's product layout), `ControlCheckTests` (the spanning divider set aside on a narrower bar, a drop on the widest), `ZonesAcrossDisplaysTests` (the pair with either display in use, no re-length at a switch, safety on the built-in bar, lowering by role).
- The tests that confirmed the superseded records: `MenuBarReadingTests`, `ZonesControllerTests`, `ZoneLayoutTests`, `DisplayZonesTests`, `EventDraggerTests`, `ItemDragTests`, `ControlRepairTests`, `ArrangementPlannerTests`, `LayoutControllerTests`, `ZonesRoomHoldTests`, `RoomCheckTests`, `NotchCheckTests`, `NotchRunTests`, `SecondaryBarLayoutTests` and `SecondaryBarControllerTests`.
- G11 runs 7 and 8 (`.tmp/g11-run7/`, `.tmp/g11-run8/`), finding 41 and the G11 row in `docs/specs/nookbar-v1.md`.
- `make smoke`.
- The owner's check T9 of SPEC-FURL-2026-11-22-002.
- `agk run decision-log check --strict`.
- The independent review.

## Revisit when

- MenuBarAgent draws its « with the spanning pair on any bar, or a bar drops it.
- A switch of the display in use with the pair collapsed shows every zone for safety in daily use.
- A third display is used, or the narrowest display is not 1512 pt wide.
- macOS changes how a bar drops long items or orders status items, or lets a status item hide on one display's bar only.
- MenuBarAgent's » moves or changes width, or Switchboard's wings reach past 48 pt beside a notch, which changes the 48 pt clearance. It sets three rules at once: Visible right of the notch (HIDE-08), the room for a click and the hold (HIDE-05, HIDE-06), and the band no delegated click enters (BAR-03).
- Another app draws over the bar beside a notch, or a click NookBar judged as fitting still opens items under a wing.
- The owner wants Hidden hidden on the LG again.
