---
id: ADR-FURL-2026-11-25-001
status: accepted
date: 2026-11-25
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/StatusItemMarginTrimmer.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarUI/StatusItemHosting.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/Probes/ProbeGatesMargins.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-24-004]
superseded-by:
refs: ["owner option card 2026-11-25 10:35: Sửa luôn: giữ khử lề 3 pt xuyên suốt khi kéo sắp xếp (Recommended)", "owner option cards 2026-11-24 23:26: Bỏ vạch | mặc định (Recommended), Adapter riêng cho 5 mục điều khiển (Recommended)", "owner go 2026-11-25 08:02: triển khai", SPEC-FURL-2026-11-25-001, SPEC-FURL-2026-11-24-005, SPEC-FURL-2026-11-19-002, ADR-FURL-2026-11-25-002, ADR-FURL-2026-11-19-001, G12, G14, HIDE-03, HIDE-10, HIDE-21, HIDE-23, HIDE-31, HIDE-32]
---

# Trim outer margins on shown zone controls, untrim only empty-zone drop targets or ControlRepair, and default divider lines off

## Rule

Trim outer margins on NookBar's five zone controls via StatusItemMarginTrimmer while shown (1 pt unmarked, 9 pt lined or Arrow), untrimming only empty-zone drop targets or ControlRepair (16 pt fallback). Default dividerLines to false, never change isVisible.

## Context

- **What the owner saw during Settings arranging on 2026-11-25 (`SPEC-FURL-2026-11-25-001`).** Installing `SPEC-FURL-2026-11-24-005` (`ADR-FURL-2026-11-24-004`) eliminated the 57 pt gap on normal zone opens (`3 pt` across Hidden's three controls), but when the owner dragged an icon in Settings › Menu Bar (`PID 99360`, unified log `10:22:20.276`–`10:22:22.910`), `ZonesController` untrimmed all five controls throughout `arrangingHolds > 0` (`2.63 s` including `arrangeCloseDelay`), opening a `49 pt` gap (`17 + 16 + 16 pt`) between `<` and the hidden icons while the `⌘`-drag ran on the menu bar and inflating `Scan arranged`'s `leftmostX` by `46 pt`. Inspection of `ItemDrag.swift` and `ControlRepair.swift` proved that drags targeting `icon` (`38 pt`) or another app's item (`>= 8 pt`) never touch any of the five zone controls; only `ControlRepair` and drops into a completely empty `Always hidden` or empty `Hidden` zone target a zone control window. On `2026-11-25 10:35` the owner chose option card A1 to keep shown controls trimmed during arranging and untrim only the exact controls needed for empty-zone drops or `ControlRepair`, retrimming immediately after landing.
- **Earlier measurements and choices (`G12`, `G14`, `SPEC-FURL-2026-11-24-005`).** Toggling `NSStatusItem.isVisible` off fails `G12` under item churn and writes `NSStatusItem VisibleCC` defaults keys. AppKit disassembly and probe `G14` on macOS 27.2.1 (`26B131`) proved `-[NSStatusItem _setInternalItemPadding:]` (`v@:d`, `64.0` trimmed / `0.0` untrimmed) shrinks all five unmarked zone controls to `1 pt` edge-to-edge while keeping `isVisible == true`, strict `minX` order in AppKit and Accessibility, and clean `length + 16 pt` collapse cycles with zero `«`.

## Decision

- **One private-call adapter (`HIDE-21`).** `NookBarCore` defines `@MainActor public protocol ControlMarginTrimming: Sendable` and `UntrimmedControlMargins`. `NookBarPlatform/StatusItemMarginTrimmer.swift` is the sole shipped file that names `_setInternalItemPadding:` or `_internalItemPadding` (enforced by `UIBoundaryTests` and `StatusItemMarginTrimmerTests`). At runtime it verifies `class_respondsToSelector(NSStatusItem.self, selector)` and that `method_getTypeEncoding` stripped of digits equals `"v@:d"`, and passes `64.0` when `trimmed == true` or `0.0` when `trimmed == false`. `StatusBarItem(icon:)`, `spacer`, `group` and `widget` never receive the trimmer.
- **Trimmed when shown, selectively untrimmed only when needed (`ZoneLayout`, `ItemDrag`, `ZonesController`, `LayoutController`).**
  - `ZoneLayout.states(..., trimMargins: Bool, untrimmedControls: Set<ControlItem>)` sets `trimmed = trimMargins && !untrimmedControls.contains(control)` on each shown zone's controls (and Always hidden's pair when confirmed empty): unmarked items (`divider` with lines off or Always hidden empty, `hiddenFiller` while Hidden shows, `extension` with Blank gap or Always hidden empty) take `DividerLength.shown` (`1 pt`, window `1 pt`), and marked items (`divider` with a line, `extension` with `arrow`) take `9 pt` (window `9 pt`). Untrimmed shown items take `1 pt` (`17 pt` window) on unmarked dividers and `0 pt` (`16 pt` window) on blank extensions and `hiddenFiller`.
  - While a zone is collapsed, its controls set `trimmed = false` so `1200/700`, `HiddenFiller` and `PressShield` keep their measured `length + 16 pt` windows.
  - `beginArranging()` keeps `untrimmedControls == []`, so normal Settings › Menu Bar drags keep all five shown controls trimmed at `1 pt` (`3 pt` across Hidden) throughout opening, dragging, `Scan arranged`, and `arrangeCloseDelay` (`450 ms`). `ZonesController.apply` calls `setTrimmed(false)` before changing length or running `LengthAnimation` only for items with `state.trimmed == false`, so already-shown trimmed controls never flicker to `16–17 pt` when another zone animates open, and no step ever passes through a `0 pt` window.
  - `ItemDrag.untrimmedControls(for:in:)` returns `[]` whenever a move is already landed or targets `icon` or another app's item; returns `[.alwaysHiddenDivider, .alwaysHiddenExtension, firstControl]` when `move.after == nil` and `identities[0]` is `firstControl` in `ControlItem.zoneControls` (`Always hidden` empty); and returns `[.alwaysHiddenDivider, .alwaysHiddenExtension, targetControl]` when `move.after` closes `Always hidden` into an empty `Hidden` zone (`targetControl` at `anchor + 1`).
  - `ZoneHolding.setUntrimmedControls(_:)` applies only while `arrangingHolds > 0` (setting `isChanging = true` and waiting `settleTime` before `everyZoneShown == true`) and clears to `[]` in `endArranging()` and `removeAll()`. `LayoutController.arrange` resets via `defer`, untrims `ControlItem.zoneControls` before `repairControlOrder` and `neededUntrimmed` before an empty-zone move—always awaiting `waitForZones()` and taking a fresh `settledReading()` so source and target coordinates match the shifted bar—and immediately resets to `[]` + `waitForZones()` after `repairControlOrder` or `awaitLanding` (refreshing `settledReading()` when `index + 1 < plan.count`), before the end-of-pass `settledReading()` and `arrangeCloseDelay`.
- **Session-wide runtime verification.** After `settleTime` on a still bar (in `finishCheck` and via non-blocking `lookAtMarginTrim()`), if any placed, drawn trimmed control item still has `window.frame.width > item.length + 2 pt`, `ZonesController` disables margin trimming for the session, emits `ZoneEvent.marginTrimOff` (`"Margin trim: off (window kept its margin)"`) once, and immediately reapplies untrimmed states.
- **Divider lines off by default (`MenuBarSettings.dividerLines`).** `MenuBarSettings.dividerLines` defaults to `false`, paired with `dividerLinesChosen: Bool?` in `settings.json`. Fresh installs, `Reset All Settings`, and legacy `settings.json` files without `"dividerLinesChosen": true` decode `dividerLines == false`; toggling `Show divider lines` in Settings › Menu Bar › Customize (or importing a backup with `"dividerLinesChosen": true`) persists `dividerLinesChosen = true` with the chosen boolean.
- **Restated from `ADR-FURL-2026-11-19-001` (still in force):**
  - `MenuBarSettings.dividerGap` is `blank` (default) or `arrow`, saved as `menuBar.dividerGap` (missing/unknown reads `blank`), shown in Settings › Menu Bar › Customize as "Gap beside the divider", and named in Copy Diagnostics' "Hiding:" line. With `arrow`, a shown zone's extension (unless Always hidden is confirmed empty) takes `DividerLength.arrow` (`9 pt`) and draws `ControlState.Line.arrow`.
  - `StatusBarItem` arms its button only while drawing `.arrow` via `StatusItemClickTarget` (dropping tagged synthetic events per `HIDE-29` and accepting plain left clicks via `pressCounts`). Pressing Hidden's arrow hides Hidden and Always hidden (`cause: .click`) and calls `PointerRevealController.spendGesture()`; pressing Always hidden's arrow hides Always hidden only. Labels and tooltips remain "Hide Hidden Items" and "Hide Always Hidden Items".
  - `StatusItemHosting.isVisible` remains read-only; NookBar's icon hides by length `0` (`HIDE-11`).

## Rejected alternatives

- **Untrimming all five controls throughout `arrangingHolds > 0` (`ADR-FURL-2026-11-24-004`).** Re-exposed a `49 pt` gap between `<` and hidden icons for `~2.6 s` on every Settings UI drag and shifted `Scan arranged`'s `leftmostX` by `46 pt`.
- **Never untrimming on empty-zone drops or `ControlRepair`.** Two adjacent `1 pt` controls leave midpoints `1.0 pt` apart (`0.25–0.75 pt` tolerance), risking pair splits under `3 pt` menu bar jitter (`finding 12`), and `ControlRepair` drags the control items themselves.
- **Process-wide `NSStatusItemSpacing = 0`, toggling `isVisible` (`G12`), `0 pt` trimmed windows, keeping legacy `dividerLines = true`, SF Symbol arrows, or per-zone gap settings.** Rejected as recorded in `ADR-FURL-2026-11-24-004` and `ADR-FURL-2026-11-19-001`.

## Consequences

- Hidden items stay `3 pt` beside NookBar's icon both during normal zone opens and throughout Settings › Menu Bar drag-and-drop arranging, while empty-zone drops and `ControlRepair` retain full `16–17 pt` drop clearance and immediately retrim to `1 pt` upon landing.
- `ADR-FURL-2026-11-24-004` becomes `superseded` by this record.

## Confirmation

- Probe `G14`, `StatusItemMarginTrimmerTests`, `UIBoundaryTests`, `ZoneLayoutTests`, `ItemDragTests`, `NookBarSettingsTests`, `FillerZonesTests`, `LayoutControllerTests`, `ZonesControllerTests`, `HidingSettingsTests`, `PointerRevealControllerTests`, `DiagnosticsReportTests`, `make smoke`, `make snapshots`, `agk run decision-log check --strict`, and independent `code-reviewer` gate.

## Revisit when

- A future macOS release removes or ignores `-[NSStatusItem _setInternalItemPadding:]` or provides a public per-`NSStatusItem` content-padding API, or WindowServer changes how `1 pt` status bar windows report frames or occlusion.
