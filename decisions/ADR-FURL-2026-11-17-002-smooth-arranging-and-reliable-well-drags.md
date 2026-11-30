---
id: ADR-FURL-2026-11-17-002
status: superseded
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarUI/LengthAnimation.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md"]
supersedes: [ADR-FURL-2026-11-16-003]
superseded-by: ADR-FURL-2026-11-17-005
refs: ["owner option cards A1 and A2 2026-11-17: AppKit NSDraggingSource well drags, 900 ms editQuiet, held pass 1, 450 ms close hold, LengthAnimation for arranging", SPEC-FURL-2026-11-17-002, SPEC-FURL-2026-11-16-005, HIDE-01, HIDE-02, HIDE-03, HIDE-10, HIDE-17, HIDE-20, HIDE-27, HIDE-30, HIDE-31, HIDE-32, PROF-06, BAR-03, SEARCH-07, SETT-01, STYLE-09]
---

# Use AppKit NSDraggingSource well drags, batch edits over 900 ms with held drags, and animate arranging transitions cleanly

## Rule

Reject MenuBarClientCore (`HIDE-20`) and keep instant AppKit transitions for normal toggles; animate `.arranging` zones with `LengthAnimation`, batch UI edits over `900 ms` with `.held` drags and a `450 ms` hold, and run well drags via `NSDraggingSource`.

## Context

Owner live runs (`PID 65995`, `make run DRAGS=post`) after `SPEC-FURL-2026-11-17-001` revealed two UX and reliability issues surpassing even third-party baselines:
1. In Settings › Menu Bar (`ZoneWellsView`), SwiftUI `.onDrag` inside a nested horizontal `ScrollView` missed rapid drags, forced `NSImage(data:)` decoding on every pointer redraw, lacked a termination callback to clear `WellDragSession` on cancelled drags (`F2`), and allowed `.running`/`.switching` notices at the top of the pane to shift the three strips downward by ~`95 pt` right after `500 ms`.
2. In `LayoutController` and `ZonesController`, `pass 1` posted `.quick` (`0 ms` hold) drags that suffered `controls-missing` retries (`13:06:55 -> 13:06:59`, `0 NookBar's`), while `beginArranging()`/`endArranging()` snapped `1080 pt` synchronously (`animated: false` under `ADR-FURL-2026-11-16-003`) immediately after the final scan, causing abrupt bar jumps and brief `"no room"` flashes. On 2026-11-17, the owner approved options `A1` and `A2` via option cards to make both dragging and menu bar animation smoother and more reliable.

## Decision

- **AppKit `NSDraggingSource` chip drags, cached icons, and fixed strip position (`A1`)**:
  - Replace `.onDrag` inside `ChipDrag` with `WellDragSourceOverlay` (`NSViewRepresentable` + `WellDragSourceView: NSView, NSDraggingSource`), starting an internal `[.move, .copy]` drag after `>= 2.5 pt` (`[]` for `.outsideApplication`), enforcing a `>= 28 × 24 pt` non-layout-expanding hit target on the overlay (`WellChipLayout` minimum width `18.0` stays intact), writing `payload` under `NSPasteboard.PasteboardType(WellPayload.dragTypeIdentifier)` (`public.utf8-plain-text`), setting drag previews with `setDraggingFrame(_:contents:)` via `WellPictureImageCache` (capped at `64` entries in memory), clearing `WellDragSession` unconditionally in `draggingSession(_:endedAt:operation:)`, preserving `toolTip`, and forwarding `scrollWheel`, `rightMouseDown`, and Control-click up `nextResponder` (returning `nil` in `hitTest(_:)` outside its bounds).
  - Add `.running` and `.switching` to `ArrangementNotices.inlineDuplicates`, keep `ZoneWellsModel.staticUnavailableNotice` above the three strips, move `ZoneWellsModel.transientNotice` (`.running`, `.switching`) + `Stop` (`cancelArrangement()`) below the strips, and animate chip `HStack` updates with `.snappy(duration: 0.16)`.
- **Smooth `.arranging` spring with synchronous toggles preserved and cohesive batch timing (`A1`, `A2`)**:
  - Increase `LayoutController.editQuiet` to `900 ms`, post `.held` (`300 ms` hold) drags from `pass 1`, and add a cancellable `zoneRelease` close-delay task (`arrangeCloseDelay = 450 ms`) after `runnerEnded()` with `activity = .waiting` so consecutive UI edits unlock early and reuse the open menu bar without closing/reopening, while `cancel()` / `stop()` cancels `zoneRelease`, resets `cancelRequested` via `lastRunCancelled`, and calls `zones.endArranging()` immediately.
  - Add `LengthAnimation.cancel()` so `ZonesController.apply(_:animated:completion:)` (`animated == false`) and `removeAll()` cancel any running spring without firing stale completions. Enable `animated: true` (`SpringCurve.dividers`, respecting Reduce Motion) solely on `beginArranging()` and `endArranging()` (`cause == .arranging`, `held == nil`), preserving synchronous 1-frame updates for `.click`, hover, scroll, leases, settings, displays, restore, and reading updates.
- **Restated still-active rules from `ADR-FURL-2026-11-16-003`**:
  - Reject `HIDE-20` (`MenuBarClientCore`) from shipped builds while keeping `ProbeConcealer` Debug-only; compact empty `Always hidden` only on complete on-screen readings (`!zonesCollapsed`, `hasAlwaysHiddenOccupants`) and retry `.placing` `3 × 50 ms` in `afterChange()`.
  - Keep default-ON multi-display `PointerReveal` (`menusEnd + 4`, secondary `rightReserved >= 180 pt`, scroll-down collapse, decoupled `ScrollGate`), unified 3-zone chip/planner order, async `OwnItemsController.start()`, locked-profile `userDrag` monitoring, `SecondaryBarController.finishPendingCapture`, third-party `MenuBarWindowsFilter` popover detection, empty-query Quick Search arrow bindings, and `.changed`-only pill settling.

## Rejected alternatives

- Animating all `ZonesController` transitions (`click`, hover, scroll, leases, shortcuts): hurts shortcut/reveal snappiness (`instantOpenAndClose`) and reintroduces mid-bar latency (`SEARCH-08`).
- Keeping `.onDrag` + `.simultaneousGesture` in SwiftUI: cannot avoid `NSScrollView` drag contention or invoke `WellDragSession.clear()` on cancelled outside drags (`F2`).
- Keeping `.quick` (`0 ms` hold) in `pass 1`: already failed `controls-missing` under live pointer activity (`13:06:55 -> 13:06:59`) as flagged in `S0` `G2`.

## Consequences

- Dragging chips horizontally inside `ScrollView(.horizontal)` responds on the first attempt with cached icons, non-shifting strip coordinates, clean cancelled-drag cleanup, and working right-click menus/tooltips/scrolling.
- Rapid drops within `900 ms` coalesce before drags begin and within `450 ms` afterward keep the menu bar steadily open, gliding smoothly along `SpringCurve.dividers` without normal toggle lag.
- Normal clicks, shortcuts, hover, scroll, and leases remain 1-frame synchronous (`U1`).

## Confirmation

Core, Platform, Storage, Scanning, and UI Swift Testing suites (`MenuBarWellsTests`, `WellDropTargetTests`, `NoticeIdentityTests`, `LayoutControllerTests`, `ZonesControllerTests`, `LengthAnimationTests`, `EventDraggerTests`, `UIBoundaryTests`, `SnapshotPictureTests`), full `make check`, `make build`, `make release`, `make sign-check CONFIG=Release`, `make lock-check`, `make smoke`, `make snapshots`, and independent V3 `code-reviewer`.

## Revisit when

SwiftUI on macOS natively resolves horizontal `ScrollView` `.onDrag` contention and exposes drag-session end callbacks, or macOS changes menu bar divider animation / Accessibility timing characteristics.
