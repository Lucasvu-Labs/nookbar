---
id: ADR-FURL-2026-11-16-003
status: superseded
date: 2026-11-16
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/MenuBarReading.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarCore/PointerReveal.swift", "NookBarKit/Sources/NookBarCore/ArrangementPlanner.swift", "NookBarKit/Sources/NookBarCore/Arranging.swift", "NookBarKit/Sources/NookBarCore/ArrangementDrop.swift", "NookBarKit/Sources/NookBarCore/ScanSchedule.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarWindows.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "NookBar/Probes/ProbeConcealer.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md"]
supersedes: [ADR-FURL-2026-11-16-002]
superseded-by: ADR-FURL-2026-11-17-002
refs: ["owner confirmation 2026-11-16: reject MenuBarClientCore after G6-activate empirical failure, focus on reliable menu bar hide/reveal, intra-zone order, launch stability", SPEC-FURL-2026-11-16-005, SPEC-FURL-2026-11-16-002, HIDE-02, HIDE-03, HIDE-10, HIDE-17, HIDE-20, HIDE-27, HIDE-30, HIDE-31, HIDE-32, PROF-06, BAR-03, SEARCH-07, STYLE-09]
---

# Reject MenuBarClientCore on macOS 27.2, keep instant AppKit divider hiding, and harden zones, pointer reveal, all-zone ordering, and launch behavior

## Rule

Reject MenuBarClientCore (HIDE-20) and keep synchronous AppKit dividers. Compact empty Always hidden only from complete on-screen readings; enable pointer reveal across displays; harden 3-zone order, startup items, locked drags, captures, popovers, and pills.

## Context

Under `ADR-FURL-2026-11-16-002`, re-running Debug `G6-activate` on macOS 27.2 (`26B123`) after passing `[NSNumber]` raw values `0...8` (`Zones.allowedRawValues(from:)`) in `ProbeConcealer.swift` proved empirically that `MBAssessmentModeAssertion` still hides Spotlight (`com.apple.MenuBarAgent`), confirming `HIDE-20` cannot ship. At the same time, real-desktop testing against menu-bar-utility parity (`SPEC-FURL-2026-11-16-005`) surfaced nine coupled gaps in menu bar usability and reliability: incomplete/off-screen readings misclassifying Always hidden as empty when spacers/widgets sat there, missing `.allShown` settle checks and `.placing` retries, default-OFF pointer reveal limited to a single display without empty-bar gap hover/click or scroll-down collapse on shown Hidden, Visible-only item ordering, unsequenced launch creation of spacers/groups/widgets, locked profiles missing immediate return-drag detection, launch captures discarded by immediate collapse, third-party popovers missed by `isMenuOpen`, left/right arrows stealing cursor edits in non-empty Quick Search navigation, and duplicate 300 ms pill settle cycles on `.collapsed`. On 2026-11-16, the owner confirmed keeping clean native frameworks (`"oke xác nhận"`) and prioritizing rock-solid menu bar behavior.

## Decision

- **Reject `HIDE-20` in shipped binaries**: Retain `Zones.allowedRawValues(from:)` and Debug-only `ProbeConcealer` solely as empirical test evidence; shipped Debug/Release binaries never link `MenuBarClientCore` or reference `MBAssessmentMode*`.
- **Harden `ZonesController` and compact Always hidden**: `MenuBarReading.hasAlwaysHiddenOccupants: Bool?` (`nil` when `zonesCollapsed` or dividers are missing/misordered) checks all apps, `.system`, `.temporary`, and `.own` items left of `alwaysHiddenDivider`. `ZonesController.noteReading(_:mainMenuBarOnScreen:)` updates only on complete on-screen readings (`reading.isComplete && mainMenuBarOnScreen && !reading.zonesCollapsed`); visibility changes including `.allShown` run `beginChange()/apply/settle()`; `afterChange()` retries up to `3 × 50 ms` while `.placing` before setting `.notPlaced`.
- **Default-ON multi-display `PointerReveal` & independent scroll**: `MenuBarSettings` defaults `revealOnHover`, `revealOnClick`, and `revealOnScroll` to `true` (preserving explicit `false` in stored JSON). `PointerReveal` scans all displays out to `menusEnd + 4` (with primary/secondary fallbacks and `rightReserved >= 180 pt` on secondary displays, resolving `await menusEnd()` only after a coarse `MenuBarGeometry.menuBarContains` hit), exposes `.collapse` targets when `Hidden` is shown (scroll down anywhere left of icon, click empty stretch left of drawn controls when Always hidden is hidden or empty) without leaking `Always hidden` on hover, and separates `ScrollGate` from hover/click `spent`.
- **Unified 3-zone order, sequential startup items, and locked drag monitor**: `ArrangementPlanner`, `Arranging`, `ArrangementDrop`, `ZoneWells`, and `ZoneWellsView` support intra-zone reordering and real-position interleaved `.spacer`/`.system` chips across `.visible`, `.hidden`, and `.alwaysHidden`. `OwnItemsController.start()` becomes `async`, awaiting `host.anchor != nil` per item (`50 × 20 ms = 1 s` timeout) before `menuBar.note(.launch)`. When `profileLocked` is true (via `LayoutController.onProfilesChanged`), `PointerRevealController` keeps monitoring `.leftMouseDragged` + `.leftMouseUp` on `MenuBarGeometry.menuBarContains` (ignoring tagged events) and fires `ScanTrigger.userDrag` (`menuBar.note(.userDrag)` when shown, `zones.showEveryZone()` when collapsed).
- **Launch pictures, popovers, Quick Search arrows, and pill settle**: `SecondaryBarController.finishPendingCapture(timeout: .milliseconds(500))` runs before `zones.noteLaunchScanEnded()` in `NookBarRuntime`; `MenuBarWindowsFilter.isOpenMenu` counts other-PID `popUpLevel` windows and `layer > normalLevel` popovers (`alpha > 0`, `minY` in `[barBottom - 6, barBottom + 24]`, `height < 0.92 * displayHeight`) while ignoring NookBar's own panels; `QuickSearchPanel` binds left/right arrows only when `content.navigation && field.stringValue.isEmpty`; and `ZoneEvent.shouldSettleStyle` limits `StyleController.zonesChanged()` to `.changed`.

## Rejected alternatives

- Shipping `MenuBarClientCore` (`HIDE-20`): rejected on empirical macOS 27.2 (`26B123`) evidence (`G6-activate` hid Spotlight).
- Reverse-engineering third-party tools: permanently barred by `ADR-FURL-2026-10-21-002`.
- Polling Accessibility continuously for pointer `menusEnd` or locked-profile drags: rejected in favor of coarse hit-gating (`MenuBarGeometry.menuBarContains`) and mouse-up drag triggers.

## Consequences

- Opening and closing zones remains synchronous (`animated: false`), and Always hidden never leaves an unexpected 1080 pt gap when occupied by spacers/widgets or when collapsed readings arrive.
- Users get responsive responsive hover/click/scroll menu bar reveal across every display out of the box while explicit `false` choices in older `settings.json` remain intact.
- Multi-zone manual arrangement, launch icon capture reliability, popover tracking during delegated clicks, and locked-profile tamper recovery work consistently using public AppKit, CoreGraphics, ScreenCaptureKit, and XPC Accessibility APIs.

## Confirmation

Core, Platform, Storage, and UI Swift Testing suites (`ZoneLayoutTests`, `MenuBarReadingTests`, `ZonesControllerTests`, `PointerRevealTests`, `PointerRevealControllerTests`, `RevealSettingsTests`, `SettingsFileTests`, `ArrangementDropTests`, `ArrangementPlannerTests`, `MenuBarWellsTests`, `OwnItemsControllerTests`, `ProfileRunsTests`, `ScanScheduleTests`, `MenuBarWindowsFilterTests`, `MenuBarWindowsTests`, `SecondaryBarControllerTests`, `QuickSearchPanelTests`, `ZoneEventLogTests`), full `make check`, `make build`, Release bundle inspection confirming absence of `MenuBarClientCore`/`MBAssessmentMode`, `make sign-check CONFIG=Release`, `make lock-check`, `make snapshots`, and `make measure`.

## Revisit when

Apple adds public API support or fixes `MenuBarClientCore` `MenuBarAgent` allow-listing in a future macOS release, or if macOS changes menu bar window levels/status item placement rules.
