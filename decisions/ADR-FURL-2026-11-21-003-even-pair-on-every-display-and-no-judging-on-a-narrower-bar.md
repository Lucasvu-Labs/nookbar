---
id: ADR-FURL-2026-11-21-003
status: superseded
date: 2026-11-21
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/MenuBarReading.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NotchCheck.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBar/Probes/ProbeGatesPairs.swift", "NookBarKit/Tests/NookBarCoreTests/ControlCheckTests.swift", "NookBarKit/Tests/NookBarCoreTests/DividerLengthTests.swift", "NookBarKit/Tests/NookBarCoreTests/ItemDragTests.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneEventLogTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneFakes.swift", "NookBarKit/Tests/NookBarUITests/ZonesAcrossDisplaysTests.swift", "NookBarKit/Tests/NookBarUITests/ZonesRoomHoldTests.swift", "scripts/smoke.sh", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", ".agents/skills/swift-feature/SKILL.md"]
supersedes: [ADR-FURL-2026-11-21-001]
superseded-by: ADR-FURL-2026-11-22-001
refs: ["owner option card 2026-11-21: Không đổi cặp nữa (Recommended), for SPEC-FURL-2026-11-21-009 and this record", SPEC-FURL-2026-11-21-009, SPEC-FURL-2026-11-21-008, SPEC-FURL-2026-11-21-001, SPEC-FURL-2026-11-20-003, SPEC-FURL-2026-11-20-001, SPEC-FURL-2026-11-19-005, SPEC-FURL-2026-11-19-003, SPEC-FURL-2026-11-16-005, ADR-FURL-2026-11-21-001, ADR-FURL-2026-11-20-001, ADR-FURL-2026-11-20-002, ADR-FURL-2026-11-19-001, HIDE-03, HIDE-05, HIDE-06, HIDE-08, HIDE-09, HIDE-10, HIDE-11, HIDE-18, HIDE-20, HIDE-23, HIDE-31, BAR-04]
---

# Collapse with the widest display's even pair on every display, and judge no long pair on a narrower bar

## Rule

With 2+ displays, collapse each zone with the widest display's even pair wherever NookBar's windows are, and judge no order or drop of a long collapsed pair on a narrower bar. Count only kept items in Always hidden. Hold Hidden where it fits; keep Visible right of the notch.

## Context

- **What the owner saw.** On 2026-11-21, with the 2560 pt LG and the 1512 pt built-in display, MenuBarAgent drew its « in the middle of the LG's menu bar while the owner used the built-in display's bar (bug 2, reported at 21:18). A click on macOS's « on the built-in display's bar collapsed that bar to NookBar's icon and a few items (bug 1(b)).
- **Why.** ADR-FURL-2026-11-21-001 collapsed with an even pair while NookBar's windows were on the widest display, and with the uneven 637/1080 pt pair once they were on a narrower one. Control Center moves the windows to the bar the owner clicks (finding 37). In the log from 21:04:56 to 21:45:58, NookBar switched to the uneven pair 11 times, each time with a click on NookBar's icon on the built-in display, and the windows stayed there 2.6 to 26.9 s. For that time the LG showed the «, as it does for every uneven pair with the LG's bar active (findings 38 and 39).
- **What the even pair does on the built-in bar.** The built-in display's bar drops a pair once both items pass about 700 pt (finding 38). With the LG's 1080 pt pair there, NookBar read its items out of order and showed every zone (finding 37), read a dropped pair as not placed, and read the order wrong for up to 1.1 s; once macOS left an icon among other apps' items (finding 38). The bar may also keep a long item drawn at its old place (finding 39).
- **The owner's choices, 2026-11-21.** First "Luôn dùng cặp đều", which SPEC-FURL-2026-11-21-008 drafted; it was paused because the order check would then show every zone or lower the LG's length on the built-in bar. Then "Đổi cặp chậm lại", a switch after 2 s on the built-in bar; the log above showed no stay that short. Then "Không đổi cặp nữa": the even pair on every display, and no judging of a long pair on a narrower bar, with the built-in bar showing the Hidden items that fit.

## Decision

### The pair (changed)

- **Lengths.** With two or more connected displays, both items of a collapsed zone take the widest display's working length (`DividerLength.starting`), whichever display holds NookBar's windows: 1080 pt for displays 2560 and 1512 pt wide. Widths compare to the whole point. Always hidden gets the same pair, unless a complete reading confirms it empty; then it stays 1 pt / 0 pt.
- **One display, or an unknown display list.** The pair is even at the working length of the display holding NookBar's windows, as before.
- **The bar of a narrower display.** Whether in use or not, it may show a collapsed zone's items that fit there, and MenuBarAgent may gather the rest; the owner accepted this.
- **Window moves.** With two or more displays, a move of NookBar's windows to another display's bar sets no length: the lengths are the same on every display. With fewer than two displays known, SPEC-FURL-2026-11-19-003's re-length still sets the lengths for the windows' display before the order or a drop is judged, at most three times in a row; items still out of order then show every zone (HIDE-23).
- **The order check.** While NookBar's windows are on a display narrower than the widest connected one and a zone is collapsed with its long pair, `ControlCheck` reads only an item turned off (`missing`) or not made (`placing`); otherwise it answers `unjudged`. NookBar then shows no zone for safety, lowers nothing, reports no `lengthsExhausted`, and clears no problem standing. It reads its items again as before once the windows are back on the widest display, or once no zone is collapsed with its long pair; from a reading not judged there until a reading in order, the second look at an order read wrong waits 600 ms, twice the 300 ms settle, as the re-length it replaces did when the windows came back. On the widest display, and with every zone shown, the check is as before ADR-FURL-2026-11-20-001: it expects nothing more. The uneven pair's set-aside rule stays in `ControlCheck` for the probes that still measure uneven pairs.
- **Lowering.** A real drop, read on the widest display, lowers the widest width's length, which both items take. With one display, a drop lowers that display's width. Each width lowers at most five times per session.
- **Settings.** The narrower-display notice stays retired. "Some items in Hidden may still be in view" may show after a change checked on a narrower bar.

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

### Carried forward from ADR-FURL-2026-11-20-002, unchanged but for two sentences

Its rule said "Never hide an item on one display's bar only". That sentence became "The bar of a display not in use" in ADR-FURL-2026-11-21-001, and is now "The bar of a narrower display" above. NookBar still never places a long item among the Visible items to hide items on one bar only. The room hold's check that reads the items in order on another display now also counts a reading not judged on a narrower display's bar.

- **Hidden held where it fits (HIDE-05).**
  - Settings › Menu Bar's Show Hidden items on a display with room (`menuBar.showsHiddenWithRoom`) is on by default. Off, HIDE-05 works exactly as before.
  - On, NookBar judges the display holding its windows: at the launch's restore; when a check reads its items in order, or does not judge them on a narrower display's bar, on a display other than at the last such check; one second after a change of the connected displays; on each full reading; and at auto-collapse.
  - On a display with room it holds Hidden shown. On one without, the zones go back to the user's choice. The hold never shows Always hidden, and it never changes `zonesAtQuit` or a display's record.
  - **Room.** With a full reading and the end of the front app's menus, NookBar takes Hidden's leftmost item, or Visible's when Hidden is empty, at the same distance from that display's right edge. The display has room when that item starts 8 pt right of both the menus' end and the notch's right edge. Without a reading, a display without a notch has room and one with a notch has none. A change of the display in use takes that display's answer at once, before any recovery or waiting collapse in the same check, so that they carry it; the answer from a reading follows.
  - **The user's choice wins.** A click or a Settings command that collapses Hidden ends the hold, and stops room checks, until the display in use changes or NookBar launches again. A command that only opens zones, or collapses Always hidden alone, keeps the hold. A return that waits, such as a recovery while the pointer is in the menu bar, takes the hold when it runs; NookBar moves nothing for the room before it.
- **Visible kept right of the notch (HIDE-08).**
  - The setting, Keep items right of the notch (`menuBar.moveFromNotch`, off by default), moves into Hidden the Visible items that leave NookBar's icon no room right of a notch.
  - **How NookBar measures.** The icon and every item right of it take their widths and the gaps the reading shows. A gap across the reading's own notch counts as the reading's median gap. The room left at the right edge counts too.
  - **The room.** That total must fit between the notch's right edge plus 48 pt and the display's right edge. The 48 pt (`NotchCheck.clearance`) is MenuBarAgent's » of 18 pt with its gap, plus the margin macOS kept beside the notch on 2026-11-20.
  - **What moves.** Items with a stable key that are not locked go, from the one next to the icon, until the rest fits. A run that does not reach its target does not count, and an item gets at most three runs a session (R10 of SPEC-FURL-2026-11-20-003); HIDE-08's holds still apply.
- **The secondary bar (BAR-04).** The bar lays its members out in one row. When the row is wider than the display less 8 pt on each side and the bar's padding, the bar takes that width, and the row scrolls sideways, starting at its right end.

## Rejected alternatives

- **The uneven pair on a narrower display, with a re-length at each switch (ADR-FURL-2026-11-21-001).** It draws the « on the LG for as long as the owner uses the built-in display's bar, and a click on the built-in bar collapses that bar.
- **Switching to the uneven pair only after 2 s on a narrower bar.** Every stay in the log lasted 2.6 to 26.9 s, so the « would still have shown each time.
- **Switching after 20 s.** It would cover 10 of the 11 stays, but the built-in bar shows the Hidden items for those 20 s anyway, then the « comes back; offered and not chosen.
- **The even pair with the order check as before (SPEC-FURL-2026-11-21-008 as drafted).** The built-in bar's readings of the long pair would show every zone for safety (findings 37 and 38), or lower the LG's length until it ran out.
- **Probing for another pair (G11).** At 21:39 G11 could not calibrate the built-in bar, which had no room left; earlier runs found no shared length that hides on both bars (below).
- **A fourth zone whose lengths switch with the display in use** (rejected in ADR-FURL-2026-11-20-002), still rejected.
- **One shared length for every display (FIX-1).** G11 found none that hides on both bars: 700/700 hid the items on the built-in bar only, 750/750 on neither, 800 to 850 on the LG only, and from 900 pt macOS moved the icon among other apps' items. This record does not ask the built-in bar to hide.
- **Counting only the keys the saved layout keeps in Always hidden.** An item NookBar cannot name, a system item, a locked item and the user's own items have no key there, yet the user or NookBar put them there; ignoring them would show them whenever Hidden shows (SPEC-FURL-2026-11-16-005 R1).
- **Moving Switchboard's pill out of Always hidden.** Where another app's new item lands is not NookBar's to fix by hand, HIDE-07 places nothing while the layout is unsettled, and the next new item may land there again.
- **Hiding an item on the built-in bar only**, with a long item placed among the Visible items. It leaves a blank gap of 600 pt or more on the LG's bar.
- **Applying HIDE-09's display records when the display in use changes.** The records hold the user's choices, not the room, and they apply only after a change of the connected displays.
- **A room rule from the notch alone.** It is kept only for when there is no reading: a narrow display without a notch may lack room too.
- **Moving only the items left of the notch.** NookBar's icon itself would still sit left of the notch.
- **Assigning the lengths by x order.** Frames can be stale, and C2 measured the swapped order.
- **One lowering counter for both widths.** A single drop would take the LG's pair to about its hiding threshold.
- **Rejected in ADR-FURL-2026-11-17-007, and still rejected:** `.held` from pass 1; more sweep steps alone; hiding the cursor through private Window Server calls.

## Consequences

- With two displays, the LG's menu bar shows no « for NookBar's zones, whichever display the owner uses (finding 38: none for 1080/1080).
- The built-in display's bar shows the Hidden and Always hidden items that fit there, in use or not, and MenuBarAgent may gather the rest; a click on macOS's « there no longer collapses that bar.
- A switch of the display in use sets no length, and the log shows no `(relength)` with two displays.
- While NookBar's windows are on the built-in bar with a zone collapsed, HIDE-23 reads only an item turned off or not made. If macOS leaves NookBar's icon among other apps' items there, every zone shows for safety once the windows are back on the LG and a second look still reads them out of order.
- A new item of another app left of Always hidden's divider keeps that zone compact and shows while Hidden shows, until the user arranges it or NookBar records the layout with the item there, as it does when it may not drag (HIDE-07).
- Not measured: three or more displays, mirroring, Sidecar, a built-in display other than 1512 pt, and ultrawide displays.
- ADR-FURL-2026-11-21-001 becomes `superseded`, and every citation of it moves here. ADR-FURL-2026-11-19-001, whose rules hold every rule of ADR-FURL-2026-11-17-007, now reads through this restatement.

## Confirmation

- New tests: `DividerLengthTests` (the even pair for every display set), `ControlCheckTests` (`unjudged` on a narrower bar, a drop on the widest), `ZonesAcrossDisplaysTests` (no re-length with two displays, no safety show for misreads on the built-in bar, the safety show back on the LG) and `ZoneEventLogTests` (the set-aside line).
- The tests that confirmed the superseded record: `MenuBarReadingTests`, `ZonesControllerTests`, `ZoneLayoutTests`, `DisplayZonesTests`, `EventDraggerTests`, `ItemDragTests`, `ControlRepairTests`, `ArrangementPlannerTests`, `LayoutControllerTests`, `ZonesRoomHoldTests`, `RoomCheckTests`, `NotchCheckTests`, `NotchRunTests`, `SecondaryBarLayoutTests` and `SecondaryBarControllerTests`.
- `make smoke`.
- The owner's check T9 of SPEC-FURL-2026-11-21-009.
- `agk run decision-log check --strict`.
- The independent review.

## Revisit when

- MenuBarAgent draws its « for an even pair on the widest display.
- The built-in display's bar keeps a 1080/1080 pair in view, or macOS leaves NookBar's icon among other apps' items in daily use.
- The owner wants the Hidden items hidden on the built-in display's bar while two displays are connected.
- A third display is used, or the narrowest display is not 1512 pt wide.
- macOS changes how a bar drops long items or orders status items, or lets a status item hide on one display's bar only.
- MenuBarAgent's » moves or changes width, which changes the 48 pt clearance.
- The owner wants Hidden hidden on the LG again.
