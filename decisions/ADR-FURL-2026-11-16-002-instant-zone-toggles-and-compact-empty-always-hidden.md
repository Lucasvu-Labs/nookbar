---
id: ADR-FURL-2026-11-16-002
status: superseded
date: 2026-11-16
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemHosting.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-08-002]
superseded-by: ADR-FURL-2026-11-16-003
refs: ["owner option cards A1 and A2 2026-11-16: instant open/close without 220 ms 1080 pt slide, keep empty Always hidden compact, fix G6-activate system list", SPEC-FURL-2026-11-16-002, SPEC-FURL-2026-11-08-002, HIDE-02, HIDE-10, HIDE-17, HIDE-23, HIDE-27, HIDE-30, HIDE-31, HIDE-32]
---

# Collapse zones in one immediate step, keep confirmed-empty Always hidden compact, and check own items through AppKit

## Rule

Collapse a zone at once (`animated: false`) using its divider+extension pair at the main display's working length, keeping Always hidden compact when a full reading confirms it empty. Never change `isVisible`; place sequentially and judge only through AppKit after settle.

## Context

`ADR-FURL-2026-11-08-002` established dual divider+extension status items per zone (never toggling `isVisible`, placed sequentially, checked via AppKit frames) because macOS 27.2 drops any single status item above `1200 pt` on a `2560 pt` display and remembers stale `NSStatusItem VisibleCC` positions. Running `LengthAnimation` over a `220 ms` spring (`HIDE-27`) between `0/1/9 pt` and `1080 pt` (`637 pt` on `1512 pt`) caused macOS to push hidden icons visibly across the middle of the menu bar (`x = 1908 -> 1840 -> 1030` in `G10`, Finding 27) and expand/collapse with a wide blank strip sliding from mid-screen, while collapsing an empty Always hidden zone pushed a second unused pair. On 2026-11-16 (option cards A1 and A2), the owner chose to drop the `220 ms` divider spring in favor of immediate length transitions (`animated: false`), leave Always hidden uncollapsed when confirmed empty by a full reading, and fix `G6-activate`'s empty `allowedSystemItems` list before deciding on `HIDE-20`.

## Decision

- Every enduring rule of `ADR-FURL-2026-11-08-002` stays in force: a zone is a divider and an extension status item (`isVisible` always `true`), created right to left once each prior item leaves `x = 0`; the working length scales to the display showing NookBar's icon (`1080 pt` on `2560 pt`, `637 pt` on `1512 pt`, lowered 10% up to five times if dropped); and `ControlCheck` reads only AppKit frames, drawn state, and `isVisible`.
- Zone visibility transitions (`ZonesController.move`) write divider and extension lengths in one synchronous step (`animated: false`, `lengthFrames += 1`), without `LengthAnimation` interpolation, while preserving the `300 ms` `settleTime` window before `ControlCheck` and `HIDE-10` line drawing (`Finding 31`).
- `ZonesController` tracks `alwaysHiddenCount: Int?`. While a full reading (`zoneCounts != nil`) confirms `0` items in Always hidden (`alwaysHiddenEmpty == true`), collapsing Always hidden leaves `alwaysHiddenDivider` at `1 pt` (no line) and `alwaysHiddenExtension` at `0 pt`. While no full reading has arrived (`alwaysHiddenCount == nil`, e.g., without Accessibility) or `alwaysHiddenCount > 0`, Always hidden collapses to `collapsedLength` so `HIDE-02` and `HIDE-30` continue to work without permissions. Whenever a reading changes `ZoneLayout.states` for the current visibility, lengths refresh immediately (or after `afterChange()` if `isChanging`).

## Rejected alternatives

- Keeping the `220 ms` `LengthAnimation` spring (or a shorter 80 ms spring): any multi-frame length interpolation across `0..1080 pt` pushes icons across mid-screen and risks transient overflow chevrons.
- Leaving Always hidden uncollapsed when `alwaysHiddenCount == nil`: breaks manual `Option-click` hiding of Always hidden when Accessibility is not granted (`HIDE-02`, `HIDE-30`).
- Shipping `MenuBarClientCore` (`HIDE-20`) immediately without re-measuring `G6-activate`: violates `docs/specs/nookbar-v1.md` S0 gate policy until macOS 27.2 proves it preserves `com.apple.MenuBarAgent` items.

## Consequences

- Opening and closing zones via AppKit dividers no longer slides icons across the middle of the screen or stretches unused Always hidden dividers when confirmed empty.
- Reconciling `noteReading` during an active settle window avoids stale collapsed widths if Always hidden gains or loses items mid-transition.
- `LengthAnimation` and `SpringCurve` remain untouched for `ProbeGatesRoom` and unit tests (`DisplayLinkTicker` continues serving `StyleOverlay`).

## Confirmation

`ZoneLayoutTests`, `ZonesControllerTests`, `ZonesWhileBarMovesTests`, `ControlCheckTests`, and `DividerLengthTests` verify empty-vs-unread Always hidden widths, instant 1-step toggles without `FrameTicker`, async `settleTime` checks, order checks, and length lowering; `make smoke` verifies placement, collapse, crash safety, and removal on quit.

## Revisit when

Owner-watched `make probes PROBE=G6-activate` succeeds (`yes`) and `HIDE-20` (`MenuBarClientCore`) is accepted for shipping builds, or a macOS update changes status-item length caps.
