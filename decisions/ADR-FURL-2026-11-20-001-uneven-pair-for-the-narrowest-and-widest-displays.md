---
id: ADR-FURL-2026-11-20-001
status: superseded
date: 2026-11-20
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBar/Probes/ProbeGatesPairs.swift", "NookBarKit/Tests/NookBarCoreTests/ItemDragTests.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "NookBarKit/Tests/NookBarUITests/ZoneFakes.swift", "scripts/smoke.sh", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", ".agents/skills/swift-feature/SKILL.md"]
supersedes: [ADR-FURL-2026-11-17-007]
superseded-by: ADR-FURL-2026-11-21-001
refs: ["owner option cards 2026-11-20: Làm, xem « rồi quyết (Recommended), Cùng cặp lệch (Recommended), Kiểm thật rồi commit (Recommended), Duyệt (Recommended) for SPEC-FURL-2026-11-20-001 and this record, Đổi R2 như đề xuất (Recommended)", SPEC-FURL-2026-11-20-001, SPEC-FURL-2026-11-19-005, SPEC-FURL-2026-11-19-003, ADR-FURL-2026-11-17-007, ADR-FURL-2026-11-19-001, HIDE-03, HIDE-09, HIDE-10, HIDE-11, HIDE-20, HIDE-23, HIDE-31]
---

# Collapse each zone with an uneven pair sized for the narrowest and widest connected displays

## Rule

Collapse each zone with its touching divider and extension: the extension at the narrowest connected display's working length, the divider at the widest's. A long item kept at its old place on a narrower bar is set aside and lowers nothing. ADR-FURL-2026-11-17-007's other rules hold.

## Context

- **The old rule.** ADR-FURL-2026-11-17-007 sized each zone's pair to the main display. SPEC-FURL-2026-11-19-003 then made that the display holding NookBar's windows.
- **Why it fails with two displays.** An NSStatusItem has one length, and each display's menu bar lays that length out in its own room (findings 37 and 38).
  - On 2026-11-19, with the 2560 pt LG in use, the 1512 pt built-in bar dropped the 1080/1080 pair. The Hidden items stayed shown there, and MenuBarAgent drew its «.
  - With the built-in display in use, 637/637 did not hide the items on the LG.
- **What G11 measured** (SPEC-FURL-2026-11-19-005), on both bars with each display in use:
  - No shared length hid the items on both bars.
  - An uneven pair did: 637/1080 (C1), its mirror (C2) and 637/1150 (C10).
  - With the built-in display in use, NookBar's order check read the long item as dropped.
- **The owner's choice, 2026-11-20:** the uneven pair, decided again after the real-bar checks (P6).

## Decision

### The pair (new)

- **Lengths.** With two or more connected displays whose working lengths differ, a collapsed zone takes an uneven pair: its extension gets the narrowest display's working length, and its divider the widest display's (`DividerLength.starting`). For displays 1512 and 2560 pt wide, that is 637 pt and 1080 pt.
  - The lengths go by role, never by x order.
  - Always hidden gets the same pair, unless a complete reading confirms it empty; then it stays 1 pt / 0 pt.
- **One display, or an unknown display list.** The pair is even, as before, and SPEC-FURL-2026-11-19-003's re-length to the windows' display still applies.
- **Window moves.** The lengths follow the set of connected displays, so a move of NookBar's windows between displays sets no length.
- **The order check.** `ControlCheck` reads a drawn long item of an uneven collapsed pair as kept at its old place when all of these hold:
  - the item's window is the set length plus 16 pt, within 2 pt;
  - it sits left of the icon;
  - it overlaps a neighbour.

  The missing and placing checks run first on every frame, and the order check on every frame but those items. On a display narrower than the widest, such an item is set aside: it is never counted as a drop and lowers nothing, and any overlap left once it is out is a real drop. On the widest display's bar, it is a real drop.
- **Lowering.** A real drop lowers the width that serves the windows' display: the narrowest width while the windows are on the narrowest display, otherwise the widest. Each width lowers at most five times per session.
- **Settings.** The narrower-display notice is retired.

### Carried forward from ADR-FURL-2026-11-17-007, unchanged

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

## Rejected alternatives

- **One shared length (FIX-1).** G11 found none that works on both bars:
  - 700/700 hid the items on the built-in bar only;
  - 750/750 hid them on neither bar;
  - 800 to 850 hid them on the LG only;
  - from 900 pt, macOS moved the icon among other apps' items.
- **Keeping today's lengths and saying so (FIX-3).** This leaves the owner's bug in place. It remains the fallback if the owner rejects the « on the LG or a real-bar check fails.
- **Assigning the lengths by x order.** Frames can be stale, and C2 measured the swapped order.
- **One lowering counter for both items.** A single drop would take the LG's pair to about its hiding threshold.
- **Removing the re-length to the windows' display.** This loses the fallback for an unknown display list.
- **Rejected in ADR-FURL-2026-11-17-007, and still rejected:**
  - `.held` from pass 1;
  - more sweep steps alone;
  - hiding the cursor through private Window Server calls.

## Consequences

- Hidden items stay out of view on both bars, whichever display is in use, and switching displays sets no length.
- With the uneven pair and the LG in use, MenuBarAgent draws its « on the LG bar (G11, runs 1 to 3). The owner decides after P6 whether to keep it.
- Not measured: three or more displays, mirroring, Sidecar, a built-in display other than 1512 pt, and ultrawide displays.
- ADR-FURL-2026-11-17-007 becomes `superseded`, and every citation of it moves here. ADR-FURL-2026-11-19-001, whose rules hold every rule of 17-007, now reads through this restatement.

## Confirmation

- New tests: `DividerLengthTests`, `ZoneLayoutTests`, `ControlCheckTests` (the set-aside and its negatives), and `ZonesAcrossDisplaysTests` (the uneven pair on both bars in the fake, a set-aside that lowers nothing, and changes to the display set).
- The tests that confirmed ADR-FURL-2026-11-17-007: `EventDraggerTests`, `ItemDragTests`, `ControlRepairTests`, `ArrangementPlannerTests` and `LayoutControllerTests`.
- `make smoke`.
- The G11 re-run, whose C0 sample uses the product's lengths.
- The owner's P6 check.
- `agk run decision-log check --strict`.
- The independent review.

## Revisit when

- The G11 re-run or P6 fails.
- The owner rejects the « on the LG.
- A third display is used, or the narrowest display is not 1512 pt wide.
- macOS changes how a bar drops long items or orders status items.
