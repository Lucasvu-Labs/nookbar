---
id: ADR-FURL-2026-11-17-004
status: accepted
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ControlRepair.swift", "NookBarKit/Sources/NookBarCore/Arranging.swift", "NookBarKit/Sources/NookBarPlatform/DisplayScale.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarPictures.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarCapture.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/ArrangementSection.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings", "docs/architecture.md", "docs/behavior.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-17-004, HIDE-01, HIDE-23, HIDE-29, BAR-02, SPEC-FURL-2026-11-16-003, SPEC-FURL-2026-11-17-001, SPEC-FURL-2026-11-17-003, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-16-003, ADR-FURL-2026-11-17-003]
---

# Read hardware Retina pixel scale for ScreenCaptureKit captures, keep saturated chromatic icons transparent, and auto-repair out-of-order controls through EventDragger

## Rule

Read `DisplayScale` hardware mode pixels with `.best` captures, treat saturated colored glyphs as `nil` polarity in `glyphsAreLight`, and repair `outOfOrder` controls via `ControlRepair` and tagged `EventDragger` drags.

## Context

Live diagnostics and screenshots on macOS 27.2 identified two root causes after `ADR-FURL-2026-11-17-003`:
1. **`1×` blurry captures and white cards behind saturated colored icons**: `SCDisplay.width` reports logical points equal to `frame.width` (`2560 == 2560.0` on a 5K `2×` display, `1512 == 1512.0` on the built-in Retina display), causing `MenuBarPictures` and `MenuBarCapture` to compute `scale = 1.0`, capture `2560×30` instead of `5120×60`, and blur icons across Settings › Menu Bar and Secondary Bar. Meanwhile `glyphsAreLight` checked only pixel luminance (`< 0.5`), misclassifying saturated colored icons (`avgChroma ~ 0.74, avgLuminance ~ 0.43`) as black dark-mode glyphs and adding a solid white card via `needsContrastingBacking`. Separately, `WellChipLayout` rounded native widths down below `pixelWidth / pointScale`, compressing fractional glyph strides.
2. **Silent drag refusal when macOS separates NookBar's controls (`outOfOrder`)**: Unified logs showed Control Center leaving `hidden-divider` and `hidden-extension` separated by third-party items (`ControlCheck.Placement.outOfOrder`). `ZonesController` held `canArrange == false`, `ZoneWellsModel` still let users drag chips before `LayoutController` refused silently (`refused: zones-problem`), and no code path repaired control order automatically or from Settings.

## Decision

- **Hardware display pixel scale and chromatic icon transparency (`NookBarPlatform`, `NookBarUI`)**:
  - Extract `DisplayScale.pixelScale(modePixelWidth:modePointWidth:scWidth:frameWidth:)` and `DisplayScale.scale(for:)` reading `CGDisplayCopyDisplayMode(display.displayID)`, and share it between `MenuBarPictures` (with `SCStreamConfiguration.captureResolution = .best` on `captureMenubarWindow`) and `MenuBarCapture`, falling back safely to `SCDisplay.width / frame.width` or `2.0`.
  - Extend `MenuBarPictures.glyphsAreLight(in:hasTransparentBackground:)` with mean weighted pixel `chroma` (`max(rgb) - min(rgb)`), returning `nil` when `avgLum < 0.5 && avgChroma >= 0.25 && avgLum >= 0.12` so saturated colored icons retain full transparency while true dark/light monochrome templates keep `false`/`true`.
  - Keep unrounded `Double(pixelWidth) / scale` and `Double(pixelHeight) / scale` in `WellChipLayout.size` and `dragPreviewSize` when `nativeHeight <= trackContentHeight`.
- **Bounded tagged control-order repair and inline ZoneWells feedback (`NookBarCore`, `NookBarUI`)**:
  - Add pure `ControlRepair` in `NookBarCore` (`PlannedMove`, `nextMove(in:ownSpans:anchorHiddenPairToIcon:)`, `landed(_:in:)`) using AppKit `ownSpans` (falling back to Accessibility frames) to bring `hidden-extension` directly left of `icon`, `hidden-divider` directly left of `hidden-extension`, and the `always-hidden` pair contiguous on the left of `hidden-divider` via `ItemDrag` drop shares (`nearShare` / `farShare`).
  - Expose `ZoneHolding.isOutOfOrder` (`ZonesController.problem == .outOfOrder`) and make `ZonesController.lookAgainAtOrder()` clear `.outOfOrder` once settled `.inOrder`.
  - Add `ArrangeJob.repairControls` (`Kind.repair`) and `LayoutController.repairControls()`: auto-trigger at most once per out-of-order streak in `noteReading` (before `isFull`) when `zonesShown && isComplete && ownItemsFound && mainMenuBarOnScreen && zones.isOutOfOrder && canDrag && !recordsDrags`, repair ahead of queued runs (`apply`, `place`, `restore`, `switchProfile`, `focusMode`, `cleanSetup`, `moveBack`, `notch`) with up to 8 tagged `EventDragger` moves under `DragSafety`, poll `waitForCanArrange()` (`50 ms` up to `showWait`), and return `.refused(.zonesProblem)` / `.failed(.controlsOutOfOrder)` (skipping `leftHalfway` on standalone `.repairControls`) if controls remain out of order.
  - Add `LayoutController.Notice.zonesProblem`, block chip drags in `ZoneWellsModel.acceptsItems` and show `staticUnavailableNotice` inline above `Visible` whenever `!zones.canArrange && !(zones.isOutOfOrder && canDrag)`, and display an inline `"Fix Order"` (`"Sửa thứ tự"`) action when `showsRepairAction` holds.

## Consequences

- Settings › Menu Bar and Secondary Bar captures render at native `2×` Retina sharpness with exact unrounded fractional point dimensions and transparent colored icons without unwanted white cards.
- Users no longer encounter silent drag refusals when macOS separates NookBar's dividers: NookBar repairs control order automatically (when authorized and not recording drags) or ahead of drops/profile switches via `EventDragger`, and clearly surfaces non-repairable `zonesProblem` states or `"Fix Order"` inline in Settings.
- `ControlCheck` safety invariants, `DragSafety` checks, and `recordsDrags` Debug/smoke isolation remain intact.

## Rejected alternatives

- Using `NSScreen` on `@MainActor` inside `MenuBarPictures` / `MenuBarCapture`: rejected because capture pipelines run off the main actor and `CGDisplayCopyDisplayMode` works lock-free from `CGDirectDisplayID`.
- Dropping `needsContrastingBacking` entirely or relaxing `ControlCheck.Placement.outOfOrder`: rejected because dark monochrome template glyphs still need backing against dark backgrounds (`SPEC-FURL-2026-11-17-001`) and `outOfOrder` prevents third-party items from leaking through collapsed dividers (`ADR-FURL-2026-11-16-003`).
- Editing Control Center preferences or using private Window Server APIs to reorder status items: rejected per `AGENTS.md` safety rules; all movements use public tagged `⌘`-drags through `EventDragger`.

## Confirmation

Unit and UI tests (`MenuBarPicturesTests`, `MenuBarCaptureTests`, `StyleBoundaryTests`, `ControlRepairTests`, `LayoutControllerTests`, `ZonesControllerTests`, `MenuBarWellsTests`, `NoticeIdentityTests`, `ArrangementSectionTests`, `UIBoundaryTests`, `StringCatalogTests`), `agk run decision-log check`, `make check`, `make build`, `make release`, `make sign-check CONFIG=Release`, `make lock-check`, `make smoke`, `make snapshots` (EN/VI visual PNG and text inspection), and independent V3 `code-reviewer`.

## Revisit when

ScreenCaptureKit changes `SCDisplay.width` semantics back to physical pixels, or macOS changes status-item `⌘`-drag reordering behavior.
