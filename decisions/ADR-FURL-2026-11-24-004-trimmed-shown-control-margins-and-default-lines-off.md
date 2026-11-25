---
id: ADR-FURL-2026-11-24-004
status: superseded
date: 2026-11-24
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/StatusItemMarginTrimmer.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarUI/StatusItemHosting.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/Probes/ProbeGatesMargins.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-19-001]
superseded-by: ADR-FURL-2026-11-25-001
refs: ["owner option cards 2026-11-24 23:26: Bỏ vạch | mặc định (Recommended), Adapter riêng cho 5 mục điều khiển (Recommended)", "owner go 2026-11-25 08:02: triển khai", SPEC-FURL-2026-11-24-005, SPEC-FURL-2026-11-19-002, ADR-FURL-2026-11-24-005, G12, G14, HIDE-03, HIDE-10, HIDE-21, HIDE-23, HIDE-31, HIDE-32]
---

# Trim outer margins on shown zone controls, default divider lines off, and keep Blank or Arrow

## Rule

Trim outer margins on NookBar's five zone controls via StatusItemMarginTrimmer while shown outside arranging (1 pt unmarked, 9 pt lined or Arrow), falling back to 16 pt margins if unavailable or ignored. Default dividerLines to false, keep Blank or Arrow, and never change isVisible.

## Context

- **What the owner saw on 2026-11-24.** After `SPEC-FURL-2026-11-24-004` added `hiddenFiller` between `hiddenDivider` and `hiddenExtension`, opening Hidden left a 57 pt visual gap (nearly two status items wide) between the rightmost hidden icon and NookBar's chevron icon (`>`): `hiddenDivider` with `dividerLines` defaulting to `true` took 25 pt (`9 + 16`), `hiddenFiller` at 0 pt took 16 pt, and `hiddenExtension` at 0 pt took 16 pt. The owner asked to eliminate the empty stretch and drop the default `|` line so hidden items sit right beside the chevron without bringing back `MenuBarAgent`'s `«` on the 2560 pt LG display.
- **Why turning items off still fails.** Gate `G12` proved on macOS 27.2 that toggling `NSStatusItem.isVisible` off and on misplaces the item to the far left of the menu bar as soon as another app's item comes and goes while it is off, and writes `NSStatusItem VisibleCC` keys into NookBar's defaults.
- **What AppKit disassembly and gate G14 proved (2026-11-24 / 2026-11-25).** Disassembly of AppKit on macOS 27.2.1 (`26B131`) showed `-[NSStatusItem _adjustLength]` computes `window.externalItemContentPadding = max(0, statusBar.contentPadding - _internalItemPadding)`, and `-[NSStatusItem _updateReplicant:]` copies `externalItemContentPadding` to secondary-display replicants. Passing `64.0` to `-[NSStatusItem _setInternalItemPadding:]` (signature `v@:d`) clamps a status item's outer window margin to `0.0` without touching `isVisible`, `UserDefaults`, or any other item. Probe `G14` (`T0` of `SPEC-FURL-2026-11-24-005`) measured live on the 2560 pt LG display: all five zone controls shrank to 1 pt edge-to-edge (`1983..1988`, Hidden's three controls taking 3 pt total instead of 57 pt, and pixel gap from the helper's icon to NookBar's icon dropping from 106 pt to 20 pt; 9 pt lined dividers taking 9 pt), `Accessibility` listed all six items in strict `minX` order, and 25 collapse/expand cycles (five with helper item churn) kept `.inOrder`, hid the helper's item with zero `«`, and wrote zero defaults keys.
- **The owner's choices (2026-11-24 23:26, go 2026-11-25 08:02).** Option A1: turn off `Show divider lines` by default while keeping the toggle in Settings › Menu Bar › Customize. Option A2: wrap `-[NSStatusItem _setInternalItemPadding:]` in a dedicated `NookBarPlatform` adapter for the five zone controls only, leaving `icon`, `spacer`, `group` and `widget` with Apple's standard margins, and falling back cleanly to 16 pt margins if macOS ever removes or ignores the selector.

## Decision

- **One private-call adapter (`HIDE-21`).** `NookBarCore` defines `@MainActor public protocol ControlMarginTrimming: Sendable` and `UntrimmedControlMargins`. `NookBarPlatform/StatusItemMarginTrimmer.swift` is the sole shipped file that names `_setInternalItemPadding:` or `_internalItemPadding` (enforced by `UIBoundaryTests` and `StatusItemMarginTrimmerTests`). At runtime it verifies `class_respondsToSelector(NSStatusItem.self, selector)` and that `method_getTypeEncoding` stripped of digits equals `"v@:d"`, and passes `64.0` when `trimmed == true` or `0.0` when `trimmed == false`. `StatusBarItem(icon:)`, `spacer`, `group` and `widget` never receive the trimmer.
- **Trimmed when shown, untrimmed when collapsed or arranging.**
  - While `ControlMarginTrimming.isAvailable` holds, session fallback has not triggered, and `arrangingHolds == 0`, `ZoneLayout.states(..., trimMargins: true, arranging: false)` sets `trimmed = true` on each shown zone's controls (and on Always hidden's pair when confirmed empty): unmarked items (`divider` with lines off or Always hidden empty, `hiddenFiller` while Hidden shows, `extension` with Blank gap or Always hidden empty) take `DividerLength.shown` (`1 pt`, window `1 pt`), and marked items (`divider` with a line, `extension` with `arrow`) take `9 pt` (window `9 pt`).
  - While a zone is collapsed, its controls set `trimmed = false` so `1200/700`, `HiddenFiller` and `PressShield` keep their measured `length + 16 pt` windows.
  - While `arrangingHolds > 0` (`beginArranging()` .. `endArranging()`), all five zone controls set `trimmed = false` (`16–25 pt` windows) so tagged `⌘`-drags target full-width AppKit windows; `beginArranging()` waits `settleTime` before reporting `everyZoneShown == true` even when already `.allShown`, and `endArranging()` retrims shown controls even if `mayCollapse()` refuses a collapse.
  - `(length, trimmed)` updates never pass through a `0 pt` window: untrimming calls `setTrimmed(false)` before setting `0 pt` or starting `LengthAnimation`, and trimming sets `length >= 1` (or finishes the spring) before calling `setTrimmed(true)`.
- **Session-wide runtime verification.** After `settleTime` on a still bar (both in `finishCheck` after a settled zone change and via non-blocking `lookAtMarginTrim()` after a launch or settings `apply`), if any placed, drawn trimmed control item still has `window.frame.width > item.length + 2 pt`, `ZonesController` disables margin trimming for the rest of the session, emits `ZoneEvent.marginTrimOff` (`"Margin trim: off (window kept its margin)"`) once, and immediately reapplies untrimmed states.
- **Divider lines off by default (`MenuBarSettings.dividerLines`).** `MenuBarSettings.dividerLines` defaults to `false`, paired with `dividerLinesChosen: Bool?` in `settings.json`. Fresh installs, `Reset All Settings`, and legacy `settings.json` files without `"dividerLinesChosen": true` decode `dividerLines == false`. Toggling `Show divider lines` in Settings › Menu Bar › Customize (or importing a backup with `"dividerLinesChosen": true`) persists `dividerLinesChosen = true` with the chosen boolean.
- **Restated from `ADR-FURL-2026-11-19-001` (still in force):**
  - **Gap beside the divider:** `MenuBarSettings.dividerGap` is `blank` (the default) or `arrow`, saved as `menuBar.dividerGap` (missing or unknown values read `blank`), shown in Settings › Menu Bar › Customize as "Gap beside the divider", and named in Copy Diagnostics' "Hiding:" line. With `arrow`, a shown zone's extension (unless Always hidden is confirmed empty) takes `DividerLength.arrow` (`9 pt`, `9 pt` window while trimmed or `25 pt` untrimmed) and draws `ControlState.Line.arrow` via `apply` and `drawLines`.
  - **Arrow press and pointer:** `StatusBarItem` arms its button only while drawing `.arrow`, through `StatusItemClickTarget` (dropping tagged synthetic mouse events per `HIDE-29` and accepting only plain left clicks via `pressCounts`). Pressing Hidden's arrow hides Hidden and Always hidden (`cause: .click`) and calls `PointerRevealController.spendGesture()` so hover and click in that stretch stay spent until the pointer leaves or changes display (scrolling still counts); pressing Always hidden's arrow hides Always hidden only. Labels and tooltips remain "Hide Hidden Items" and "Hide Always Hidden Items".
  - **Invariants:** `StatusItemHosting.isVisible` remains read-only (no control item is ever turned off); NookBar's icon hides by length `0` (`HIDE-11`).

## Rejected alternatives

- **Process-wide `NSStatusItemSpacing = 0` in `UserDefaults.argumentDomain`.** Strips Apple's native padding from NookBar's `icon`, `spacer`, `group` and `widget` as well, and blurs the boundary of `ADR-FURL-2026-11-03-005`.
- **Turning `hiddenFiller` or extensions off (`isVisible = false`) while shown.** Fails `G12` when another app's item comes and goes while off, and writes `NSStatusItem VisibleCC` keys to defaults.
- **Trimming to `0 pt` length (`0 pt` window).** Risks equal `minX` coordinates across adjacent controls, `0 pt` spans skipped by `ownSpans`, or invisible occlusion states; `1 pt` keeps positive width, strict `minX` order, and `.visible` occlusion (`G14`).
- **Keeping `dividerLines = true` on upgrade without `dividerLinesChosen`.** Every existing user's `settings.json` already wrote `"dividerLines": true` from the old default, so changing only the Swift default would leave the `|` line and extra width in place on the owner's Mac.
- **SF Symbol arrow, pointer-reveal arrow routing, or per-zone gap settings.** Still rejected for the reasons recorded in `ADR-FURL-2026-11-19-001`.

## Consequences

- While Hidden shows with default settings (`dividerLines == false`, `dividerGap == .blank`), the three Hidden control windows take `3 pt` in total (`1 + 1 + 1 pt`) instead of `57 pt`, placing hidden items right beside NookBar's icon. Turning `Show divider lines` or `Arrow` on draws `|` or `‹` in `9 pt` right beside the icon (`U4`).
- Collapsed zones and `⌘`-drag arranging runs keep exact `length + 16 pt` windows, preserving `1200/700`, `HiddenFiller`, `ControlCheck` and `PressShield` (`ADR-FURL-2026-11-24-005`, `ADR-FURL-2026-11-24-003`).
- `-[NSStatusItem _setInternalItemPadding:]` joins section 6 of `docs/specs/nookbar-v1.md` (`HIDE-21`), with automatic session-wide fallback to untrimmed 16 pt margins if a future macOS release removes or ignores it.
- `ADR-FURL-2026-11-19-001` becomes `superseded` by this record.

## Confirmation

- Probe `G14` (`NookBar/Probes/ProbeGatesMargins.swift`, `.tmp/owner-checks/2026-11-25-margins/t0/`).
- Unit and boundary tests: `StatusItemMarginTrimmerTests`, `UIBoundaryTests`, `ZoneLayoutTests`, `NookBarSettingsTests`, `FillerZonesTests`, `ZonesControllerTests`, `HidingSettingsTests`, `PointerRevealControllerTests`, `DiagnosticsReportTests`.
- Snapshots (`settings-menu-bar-*`, `divider-gap-arrow*`, `settings-menu-bar-gap-arrow`) and `make smoke`.
- V3 verification chain, `agk run decision-log check --strict`, and independent `code-reviewer` gate.

## Revisit when

- A future macOS release removes or ignores `-[NSStatusItem _setInternalItemPadding:]` (logged via `Margin trim: off (window kept its margin)`) or offers a public per-`NSStatusItem` content-padding API.
- WindowServer or Accessibility changes how `1 pt` status bar windows report frames or occlusion on a future macOS version.
