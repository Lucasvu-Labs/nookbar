---
id: ADR-FURL-2026-11-21-001
status: superseded
date: 2026-11-21
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/MenuBarReading.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NotchCheck.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBar/Probes/ProbeGatesPairs.swift", "NookBarKit/Tests/NookBarCoreTests/ItemDragTests.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneFakes.swift", "NookBarKit/Tests/NookBarUITests/ZonesAcrossDisplaysTests.swift", "NookBarKit/Tests/NookBarUITests/ZonesRoomHoldTests.swift", "scripts/smoke.sh", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", ".agents/skills/swift-feature/SKILL.md"]
supersedes: [ADR-FURL-2026-11-20-001, ADR-FURL-2026-11-20-002]
superseded-by: ADR-FURL-2026-11-21-003
refs: ["owner option cards 2026-11-21: Cả hai (Recommended), A và B, Duyệt (Recommended) for SPEC-FURL-2026-11-21-001 and this record", SPEC-FURL-2026-11-21-001, SPEC-FURL-2026-11-20-003, SPEC-FURL-2026-11-20-001, SPEC-FURL-2026-11-19-005, SPEC-FURL-2026-11-19-003, SPEC-FURL-2026-11-16-005, ADR-FURL-2026-11-20-001, ADR-FURL-2026-11-20-002, ADR-FURL-2026-11-19-001, HIDE-03, HIDE-05, HIDE-06, HIDE-08, HIDE-09, HIDE-10, HIDE-11, HIDE-18, HIDE-20, HIDE-23, HIDE-31, BAR-04]
---

# Collapse with an even pair on the widest display in use, and count only kept items in Always hidden

## Rule

Collapse each zone with an even pair at the widest display's length while NookBar's windows are on that display, else with the uneven pair. Count another app's named item in Always hidden only when the saved layout keeps it there. Hold Hidden shown where it fits; keep Visible right of the notch.

## Context

- **What the owner saw.** On 2026-11-21 at 11:21, with the 2560 pt LG in use, MenuBarAgent drew its « in the middle of the LG's menu bar, at about x 1275 pt, right after Switchboard's "Giữ sáng" pill. The owner asked for no « on the LG at all.
- **Why the « came back.**
  - ADR-FURL-2026-11-20-001 collapsed every zone with an uneven pair, 637 pt and 1080 pt, whichever display was in use. With the LG in use, MenuBarAgent draws its « on the LG's bar for an uneven pair in every sample, and never for 1080/1080 (findings 38 and 39). That record named the owner's rejection of this « under "Revisit when".
  - ADR-FURL-2026-11-20-002 expected no « while Always hidden was confirmed empty. But Always hidden counted any item left of its divider. Switchboard's pill, a new item that the saved layout did not know (the profile in use keeps `alwaysHidden: []`), sat there, so the always-hidden pair collapsed long and uneven.
  - NookBar could not move the pill out: the layout stayed unsettled after a failed drag at 10:22:49, and Restore failed at 11:30:51 ("not-found after 4 drags").
- **The owner's choice, 2026-11-21:** "A và B". A: the even pair while the widest display is in use. B: Always hidden counts only the items the owner keeps there.

## Decision

### The pair (changed)

- **Lengths.** With two or more connected displays whose working lengths differ, the display in use decides the pair. The display in use is the one holding NookBar's windows, else the one they were last on; widths compare to the whole point.
  - On the widest display, both items of a collapsed zone take the widest display's working length (`DividerLength.starting`): 1080 pt for a 2560 pt display.
  - On a narrower display, the pair is uneven, by role: the extension gets the narrowest display's working length, and the divider the widest display's. For displays 1512 and 2560 pt wide, that is 637 pt and 1080 pt. The lengths go by role, never by x order.
  - Always hidden gets the same pair, unless a complete reading confirms it empty; then it stays 1 pt / 0 pt.
- **One display, or an unknown display list.** The pair is even, as before.
- **The bar of a display not in use.** While the widest display is in use, a collapsed zone hides on that display's bar. The bar of a narrower display not in use may show the zone's items and MenuBarAgent's « there; the owner accepted this.
- **Window moves.** When NookBar's windows move to a display of another width while a zone is collapsed, NookBar sets that display's pair on the same zones before it judges their order or a drop. This is SPEC-FURL-2026-11-19-003's re-length, at most three times in a row. While it applies, no zone shows for safety. If NookBar's items are still out of order once it stops, every zone shows for safety (HIDE-23).
- **The order check.** `ControlCheck` reads a drawn long item of an uneven collapsed pair as kept at its old place when all of these hold:
  - the item's window is the set length plus 16 pt, within 2 pt;
  - it sits left of the icon;
  - it overlaps a neighbour.

  The missing and placing checks run first on every frame, and the order check on every frame but those items. On a display narrower than the widest, such an item is set aside: it is never counted as a drop and lowers nothing, and any overlap left once it is out is a real drop. With the even pair on the widest display, the check expects nothing more, as before ADR-FURL-2026-11-20-001.
- **Lowering.** A real drop lowers the width that serves the windows' display: the narrowest width while the windows are on the narrowest display, otherwise the widest. Both items of the even pair take the lowered length. Each width lowers at most five times per session.
- **Settings.** The narrower-display notice stays retired.

### Always hidden's items (changed)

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

### Carried forward from ADR-FURL-2026-11-20-002, unchanged but for one sentence

Its rule said "Never hide an item on one display's bar only". That sentence becomes "The bar of a display not in use" above. NookBar still never places a long item among the Visible items to hide items on one bar only.

- **Hidden held where it fits (HIDE-05).**
  - Settings › Menu Bar's Show Hidden items on a display with room (`menuBar.showsHiddenWithRoom`) is on by default. Off, HIDE-05 works exactly as before.
  - On, NookBar judges the display holding its windows: at the launch's restore; when a check reads its items in order on a display other than at the last such check; one second after a change of the connected displays; on each full reading; and at auto-collapse.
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

- **Keeping the uneven pair on every display and accepting the « (ADR-FURL-2026-11-20-001).** The owner rejected the « on the LG.
- **A fourth zone whose lengths switch with the display in use** (rejected in ADR-FURL-2026-11-20-002). This record adds no zone: only the extension of each existing pair changes length at a switch, through the re-length that SPEC-FURL-2026-11-19-003 already runs with one display. At a switch with 1080 pt lengths, finding 38 read the order wrong for up to 1.1 s, and macOS once left NookBar's icon among other apps' items. The owner accepted that risk on the option card; the re-length runs before the order is judged, and an order still wrong after it shows every zone for safety.
- **One shared length for every display (FIX-1).** G11 found none that works on both bars: 700/700 hid the items on the built-in bar only, 750/750 on neither, 800 to 850 on the LG only, and from 900 pt macOS moved the icon among other apps' items.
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

- With the widest display in use, its menu bar shows no « for NookBar's zones (finding 38: none for 1080/1080).
- With the LG in use, the built-in display's dimmed bar may show the Hidden and Always hidden items, with MenuBarAgent's « there; finding 38 measured 1080/1080 dropped on the built-in bar.
- With the built-in display in use, the zones hide on both bars, as with ADR-FURL-2026-11-20-001.
- A switch of the display in use with a zone collapsed sets the lengths again, and the log shows `(relength)`. P6's "switching displays sets no length" no longer holds.
- A new item of another app left of Always hidden's divider keeps that zone compact and shows while Hidden shows, until the user arranges it or NookBar records the layout with the item there, as it does when it may not drag (HIDE-07).
- Not measured: three or more displays, mirroring, Sidecar, a built-in display other than 1512 pt, and ultrawide displays.
- ADR-FURL-2026-11-20-001 and ADR-FURL-2026-11-20-002 become `superseded`, and every citation of them moves here. ADR-FURL-2026-11-19-001, whose rules hold every rule of ADR-FURL-2026-11-17-007, now reads through this restatement.

## Confirmation

- New tests: `DividerLengthTests` (the even pair on the widest display), `MenuBarReadingTests` (the items Always hidden counts), `ZonesAcrossDisplaysTests` (the even pair on the LG, the re-length at a switch, and the safety show after it) and `ZonesControllerTests` (Always hidden compact for an item the layout does not keep there).
- The tests that confirmed the superseded records: `ControlCheckTests`, `ZoneLayoutTests`, `DisplayZonesTests`, `EventDraggerTests`, `ItemDragTests`, `ControlRepairTests`, `ArrangementPlannerTests`, `LayoutControllerTests`, `ZonesRoomHoldTests`, `RoomCheckTests`, `NotchCheckTests`, `NotchRunTests`, `SecondaryBarLayoutTests` and `SecondaryBarControllerTests`.
- `make smoke`.
- The owner's check T8 of SPEC-FURL-2026-11-21-001.
- `agk run decision-log check --strict`.
- The independent review.

## Revisit when

- MenuBarAgent draws its « for an even pair on the widest display, or stops drawing it for an uneven one.
- Switches of the display in use show every zone for safety in daily use.
- A third display is used, or the narrowest display is not 1512 pt wide.
- macOS changes how a bar drops long items or orders status items, or lets a status item hide on one display's bar only.
- MenuBarAgent's » moves or changes width, which changes the 48 pt clearance.
- The owner wants Hidden hidden on the LG again.
