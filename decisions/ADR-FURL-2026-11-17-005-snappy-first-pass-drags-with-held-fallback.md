---
id: ADR-FURL-2026-11-17-005
status: superseded
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarSnapshots.swift", "NookBarKit/Tests/NookBarPlatformTests/EventDraggerTests.swift", "NookBarKit/Tests/NookBarUITests/LayoutControllerTests.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md"]
supersedes: [ADR-FURL-2026-11-17-002]
superseded-by: ADR-FURL-2026-11-17-007
refs: ["owner confirmation 2026-11-17: 'thử đi em nhìn cho UX' after pass-1 drag speedup proposal", SPEC-FURL-2026-11-17-005, ADR-FURL-2026-11-17-002, ADR-FURL-2026-11-17-004, ADR-FURL-2026-11-08-003, HIDE-01, HIDE-25, HIDE-29]
---

# Post pass-1 and initial control-repair drags at 157 ms snappy cadence with 830 ms held fallback on retry

## Rule

Post pass-1 and first-try control-repair drags at `.snappy` (15 ms settle, 70 ms ⌘ hold, 12 × 6 ms) with `.held` (830 ms) fallback on retry; retain ADR-002 NSDraggingSource wells, 900 ms batching, 450 ms hold, LengthAnimation, and HIDE-20 rejection.

## Context

Live owner validation (`PID 30529`, `make run DRAGS=post`) after `SPEC-FURL-2026-11-17-004` confirmed sharp icons and working arrangements, but revealed noticeable pointer drag lag because `ADR-FURL-2026-11-17-002` required `.held` (`30 ms` pointer settle + `300 ms` hold + `20 × 25 ms` sweep = `830 ms`) on every drag (`pass 1`, `pass 2`, and `repairControlOrder`). Watching the pointer sit on the menu bar for 0.3 s and slowly crawl across items for 0.5 s felt sluggish compared to baseline tools, while `.quick` (`0 ms` hold) had previously failed occasionally on `pass 1`. On 2026-11-17, the owner approved testing faster pass-1 drags with reliable `.held` fallback (`"thử đi em nhìn cho UX"`).

## Decision

- **Fast held pass-1 drag cadence (`DragPace.snappy`)**:
  - Add `DragPace.snappy` in `NookBarCore/Ports.swift`, retaining `.quick` (`30 ms / 0 ms / 20 × 6 ms`) and `.held` (`30 ms / 300 ms / 20 × 25 ms`) and keeping `EventDragger.moves = 20` unchanged for `.quick`/`.held` API compatibility.
  - Refactor `EventDragger.drag(from:to:pace:)` around one shared `PaceTiming` table and single drag loop (`.snappy` = `15 ms` mouse-in-use settle + `70 ms` initial `⌘` + left-button hold + `12` steps × `6 ms` = `157 ms`, logging `"Posted a drag of \(timing.moves) moves"`), preserving `SyntheticEvent.tag`, `CGPreflightPostEventAccess()`, `mouseInUse` checks, and `releaseHeld()`.
- **Automatic `.held` retry fallback (`LayoutController`)**:
  - Parameterize `LayoutController.executeDrag(pace:...)` and pass `.snappy` for `pass 1` of `run(_:)` and for each distinct step in `repairControlOrder`, escalating automatically to `.held` (`830 ms`) on `pass 2` or whenever `repairControlOrder` immediately retries an unlanded `(control, anchor, beforeAnchor)` move.
- **Restated still-active rules from `ADR-FURL-2026-11-17-002`**:
  - Keep AppKit `WellDragSourceOverlay` (`NSDraggingSource`, `2.5 pt` drag threshold, `28 × 24 pt` overlay hit targets, 64-entry `WellPictureImageCache`, guaranteed `WellDragSession.clear()`, forwarding scroll/menus/tooltips), inline/transient `ZoneWells` notices, `900 ms` `editQuiet` coalescing, `450 ms` `arrangeCloseDelay`, `LengthAnimation` (`SpringCurve.dividers`) solely on `.arranging` while keeping toggles synchronous, and `HIDE-20` rejection (`ProbeConcealer` Debug-only).

## Rejected alternatives

- Keeping `.held` (`830 ms`) on `pass 1`: keeps ~0.83 s visible pointer lag on every moved icon.
- Reducing `.held` directly to ~`150 ms`: removes the deliberate `830 ms` retry fallback needed if macOS Control Center or a busy system misses a fast pass-1 drag.
- Hiding the cursor globally via private Window Server `CGS` properties (`SetsCursorInBackground`): introduces unsupported SPI coupling and risks stuck cursor visibility on termination.

## Consequences

- Typical pass-1 drags and initial control-order repairs complete in `~157 ms` (5.3× faster cursor trip) using public HID `CGEvent` posting while keeping every safety guard and automatic `830 ms` retry fallback.
- `ADR-FURL-2026-11-17-002` becomes `superseded` (`superseded-by: ADR-FURL-2026-11-17-005`) with all non-timing UI/animation/safety rules carried forward intact.

## Confirmation

`EventDraggerTests` (R1.a/R1.b `.snappy` 16-event/14-sleep `157 ms` trace and `releaseHeld()` mid-drag, plus `.quick`/`.held` coverage), `ScanBoundaryTests`, `LayoutControllerTests` (`pass 1 = .snappy`, `pass 2 = .held`, `repairControlOrder` same-step retry escalation), `ProfileRunsTests`, `make check`, `make build`, `make release`, `make sign-check CONFIG=Release`, `make lock-check`, `make snapshots`, `agk run decision-log check`, independent V3 `code-reviewer`, and owner live check with `make run DRAGS=post`.

## Revisit when

macOS Control Center drag recognition timing changes on a future release, requiring tuning `70 ms` hold / `12 × 6 ms` sweep on `pass 1`.
