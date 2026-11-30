---
id: ADR-FURL-2026-11-17-007
status: superseded
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBarKit/Tests/NookBarCoreTests/ItemDragTests.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", ".agents/skills/swift-feature/SKILL.md"]
supersedes: [ADR-FURL-2026-11-17-005]
superseded-by: ADR-FURL-2026-11-20-001
refs: ["owner option-card approval 2026-11-17: Recommended (~470 ms pass-1 .snappy with target dwell, rightward anchor clearance, and ~960 ms .held fallback)", SPEC-FURL-2026-11-17-007, ADR-FURL-2026-11-17-005, ADR-FURL-2026-11-17-002, ADR-FURL-2026-11-17-004, ADR-FURL-2026-11-08-003, HIDE-01, HIDE-10, HIDE-11, HIDE-20, HIDE-25, HIDE-27, HIDE-29, HIDE-31]
---

# Balance pass-1 snappy drags at 470 ms with target dwell, rightward anchor clearance, and 900 ms landing cap

## Rule

Post pass-1 drags at `.snappy` (470 ms with 80 ms target dwell) with 900 ms landing cap and `.held` (960 ms) retry, clear rightward drops past non-zone anchors, and retain ADR-005 zone pairs, LengthAnimation, NSDraggingSource wells, and HIDE-20 rejection.

## Context

Live owner testing (`PID 62297`, `make run DRAGS=post`) showed that `ADR-FURL-2026-11-17-005`'s `157 ms` `.snappy` pace (`15 ms` settle, `70 ms` `⌘` hold, `12 × 6 ms` sweep, `0 ms` target dwell, `0 ms` post-release settle) missed `pass 1` `2/2` times when moving items from `Hidden` to `Visible`, then waited a full `2.5 s` (`landingLimit`) plus `settledReading` (~`4.0 s`) before `pass 2` (`.held`) succeeded:
1. After an untagged mouse drag inside `Settings › Menu Bar`, `70 ms` initial `⌘` hold and `6 ms` step sweep with zero dwell at `end` before `.leftMouseUp` (and immediate cursor warp back to `origin`) did not give macOS 26/27 Control Center enough time to latch reorder mode and animate the drop gap open.
2. Rightward drags (`from < anchor`) targeted `0.75` of `anchor` (`6–9 pt` past pre-drag midpoint), leaving half the dragged icon overlapping `anchor` instead of clearing its right edge; meanwhile `ItemDrag.landed` rejected moves whenever a NookBar group/spacer/widget or `.system` item sat adjacent to `anchor`.

On 2026-11-17, the owner selected the Recommended option card (`SPEC-FURL-2026-11-17-007`) to replace `157 ms` `.snappy` with a `470 ms` dwell-stabilized `.snappy` pace, rightward drop clearance, and faster retry escalation.

## Decision

- **Dwell-stabilized drag pacing (`EventDragger` & `DragPace`)**:
  - Extend `EventDragger.PaceTiming` with `endHold` (inside the `releaseHeld()` cancellation scope before `.leftMouseUp`) and `afterUp` (after `.leftMouseUp`, outside `catch`, before restoring `origin`).
  - Set `DragPace.snappy` to `25 ms` mouse-in-use settle + `180 ms` initial `⌘` hold + `16 × 10 ms` sweep + `80 ms` target dwell (`endHold`) + `25 ms` post-release settle (`afterUp`) = `470 ms` (`20` tagged events).
  - Set `DragPace.held` to `30 ms` settle + `300 ms` initial `⌘` hold + `20 × 25 ms` sweep + `100 ms` `endHold` + `30 ms` `afterUp` = `960 ms` (`24` tagged events), while keeping `DragPace.quick` (`30 ms / nil / 20 × 6 ms / nil / nil`) and `EventDragger.moves = 20` unchanged and preserving `SyntheticEvent.tag`, `CGPreflightPostEventAccess()`, `mouseInUse`, and `releaseHeld()`.
- **Rightward anchor clearance and non-planner tolerance (`ItemDrag`)**:
  - When `from < anchor` for `.item` or `.control(.icon)` and `anchor + 1` is not a zone divider/extension (`ControlItem(identities[anchor + 1])?.zone == nil`) with `span(anchor + 1)` width `>= 8 pt` (`ownSpans` preferred over scanned frames), place `end` at `0.25` across `span(anchor + 1)` so the dragged item clears `anchor`'s right edge without crossing `anchor + 1`'s midpoint; keep `0.75` across `anchor` for leftward moves, trailing bar edges, or anchors immediately preceding a zone divider/extension pair.
  - Update `ItemDrag.landed` to verify every present `(divider, extension)` zone pair remains adjacent (`abs(dIdx - eIdx) == 1`) and accept intervening non-planner items (`.system`, `LockedItems`, or `.own` non-`ControlItem` spacers/groups/widgets) across `0..<index` (`after == nil`) or `(anchor + 1)..<index` (`index > anchor`).
- **Bounded pass-1 landing wait (`LayoutController`)**:
  - Cap `awaitLanding` after `.snappy` drags (`pass 1` in `run(_:)` and first-try steps in `repairControlOrder`) at `firstPassLandingLimit = 900 ms` while retaining `landingLimit = 2500 ms` on `.held` retries (`pass 2` and repeated same-step control repairs).
- **Restated still-active rules carried forward from `ADR-FURL-2026-11-17-005`**:
  - Each zone collapses with its touching two-item `(divider, extension)` pair scaled to the main display (`HIDE-09`, `HIDE-10`, `HIDE-31`), keeping `Always hidden` compact (`1 pt / 0 pt`) only when a complete on-screen reading confirms zero occupants (`hasAlwaysHiddenOccupants == false`), hiding NookBar's icon by `length = 0` rather than `isVisible` (`HIDE-11`), keeping multi-display `PointerReveal` (`revealOnHover`, `revealOnClick`, `revealOnScroll`) enabled by default (`HIDE-03`), and rejecting `MenuBarClientCore` (`HIDE-20`) in shipped builds (`ProbeConcealer` Debug-only).
  - Keep AppKit `WellDragSourceOverlay` (`NSDraggingSource`, `2.5 pt` threshold, `28 × 24 pt` overlay hit targets, 64-entry `WellPictureImageCache`, guaranteed `WellDragSession.clear()`, responder forwarding), inline/transient `ZoneWells` notices, `900 ms` `editQuiet` batching, `450 ms` `arrangeCloseDelay`, and `LengthAnimation` (`SpringCurve.dividers`) exclusively on `.arranging` while keeping normal clicks/hover/scroll/leases synchronous (`animated: false`).

## Rejected alternatives

- Using `.held` (`830 ms` / `960 ms`) from `pass 1`: doubles visible cursor hold/sweep latency on every routine drag when `470 ms` with `80 ms` target dwell and cleared drop geometry suffices.
- Increasing sweep steps alone while keeping `70 ms` initial `⌘` hold and `0 ms` target dwell: still fails Control Center's `⌘`-latch after untagged mouse input and still releases before gap animation settles.
- Hiding the cursor via private Window Server `CGS` properties: violates the public-API boundary and risks leaving the cursor hidden on crash.

## Consequences

- Pass-1 UI arrangements and initial divider repairs complete in `~470 ms` with reliable `⌘` latching, gap dwell, and rightward clearance, while any rare missed pass-1 drag escalates to `.held` (`960 ms`) within `900 ms` instead of stalling `2.5 s`.
- `ADR-FURL-2026-11-17-005` becomes `superseded` (`superseded-by: ADR-FURL-2026-11-17-007`) with all carried zone, pointer-reveal, UI well, animation, and safety rules restated above.

## Confirmation

`EventDraggerTests` (`.snappy` 20-event/20-sleep `470 ms` trace, `.held` 24-event/24-sleep `960 ms` trace, `endHold` interruption releasing at `start`, `afterUp` cancellation restoring `origin` without re-releasing), `ScanBoundaryTests`, `ItemDragTests` (rightward `0.25` next-item clearance, zone-pair preservation, non-planner `landed`), `ControlRepairTests`, `ArrangementPlannerTests`, `LayoutControllerTests` (`firstPassLandingWaitBoundedAt900ms`, `.snappy` -> `.held` escalation), `ProfileRunsTests`, full V3 gates (`make check`, `make build`, `make release`, `make smoke`, `make snapshots`, `make sign-check CONFIG=Release`, `make lock-check`), `agk run decision-log check --strict`, independent V3 `code-reviewer`, and owner live check (`make run DRAGS=post`).

## Revisit when

A future macOS release changes Control Center status-item reorder latching or gap-opening animation timing.
