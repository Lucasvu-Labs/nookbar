---
id: ADR-FURL-2026-11-17-006
status: superseded
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPane.swift", "NookBarKit/Sources/NookBarUI/SettingsWindowController.swift", "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-26-002
refs: ["owner confirmation 2026-11-17: option cards A1, A2, A3 (Recommended) on SPEC-FURL-2026-11-17-006", SPEC-FURL-2026-11-17-006, ADR-FURL-2026-11-09-001, ADR-FURL-2026-11-17-001, ADR-FURL-2026-11-17-004, ADR-FURL-2026-11-17-005, BAR-01, BAR-02, BAR-03, BAR-04, BAR-06, HIDE-03, HIDE-06, HIDE-09, HIDE-29, SETT-04]
---

# Retina 1:1 Secondary Bar chrome, always-open mode with 350 ms hover dismissal, multi-display room checks, and pre-click control repair

## Rule

Render `SecondaryBarPanel` items 1:1 Retina (`<= 220 × 26 pt`) on adaptive indigo `NSGlassEffectView`, opt into `alwaysShow` with `350 ms` hover dismissal, project `RoomCheck` onto the clicked display, repair `.outOfOrder` controls before leasing, and guard non-empty group removal.

## Context

After upgrading menu bar zone strips and pass-1 drags in `SPEC-FURL-2026-11-17-001` through `005`, `SecondaryBarPanel` and its trigger/click pipeline still carried slice-6 limitations: cells clamped at `64 × 24 pt`, decoded PNGs per cell without `WellPictureImageCache` or `pointScale`, lacked `"App – Item"` tooltips and hover/press pills on a dark `.menu` material, ignored multi-display notch geometry in `RoomCheck`, had no `"Always open Secondary Bar"` setting or hover auto-dismiss, refused delegated clicks when controls were temporarily `.outOfOrder` instead of repairing them, and let `OwnItemsController.removeGroup`/`removeMember` mutate `layout.json` while missing drag permission.

## Decision

- **1:1 Retina Secondary Bar chrome & Quick Search safety (A1)**:
  - Raise `SecondaryBarLayout.widest` to `220 pt` and `rowHeight` to `26 pt`, populate `BarMember.itemName` and `BarContent.Cell.tooltipText` (`"\(appName) – \(itemName)"` when distinct), size picture cells via `WellChipLayout.size` (`+ 4 pt` pill padding, clamped `16...220`), decode via `WellPictureImageCache.shared` with `.copy()` in `SecondaryBarCell.image(for:appIcon:fitting:)` (leaving cached `NSImage` sizes untouched and clamping `QuickSearchRowView` to `20 × 20 pt`), and style `SecondaryBarContentView` with `NSGlassEffectView`, adaptive indigo `CAGradientLayer` (`ZoneWellTheme.isDarkBackdrop`), `12 pt` continuous corners, opposing-polarity-only contrasting pills, and per-cell `NSTrackingArea` hover/press pills.
- **Opt-in `alwaysShow` mode & `350 ms` hover dismissal (A2)**:
  - Add `SecondaryBarSettings.alwaysShow: Bool` (default `false`, omitted in encoded JSON when `false`, reset by `SETT-04`) bound to Settings › Secondary Bar (`"Always open Secondary Bar"`).
  - When `alwaysShow == true` and zones are collapsed, icon clicks, Show/Hide widgets, and `PointerRevealController` `.show` gestures open `SecondaryBarPanel` directly without `performMenusEnd` or `zones.click` (while still collapsing already-shown zones normally).
  - Track `pointerInMenuBar` (`PointerRevealController.onBarExited` symmetric with `onBarEntered`) and `panelHoveredSlots` (`BarPresenting.onPointerHoverChanged`) so hover-opened bars (`CloseReason.hoverExited`) auto-dismiss `350 ms` after the pointer exits both regions and cancel dismissal if the pointer enters the panel or returns to the menu bar within `350 ms`.
- **Multi-display notch checks, pre-click control repair, and Groups parity (A3)**:
  - Project `RoomCheck.leftmostFrame(of:in:)` from its holding display via `NotchCheck.span` and `menusEnd` relative to its source display's left edge before checking the clicked target display's own notch (`RoomCheck.fits(zones:in:menusEnd:on:displays:)`).
  - Extend `LeaseHolding` with `isOutOfOrder: Bool` (default `false`; implemented by `ZonesController`) and add `repairControlsAndWait()` on `LayoutController`, wired into `ClickDelegator` so `!canArrange && isOutOfOrder` repairs via tagged `EventDragger` moves before leasing (failing with `.zonesProblem` if repair fails or controls are not `.outOfOrder`, and refusing `.recording` without repair).
  - Require `OwnItemsController.dragRefusal()` before `removeMember` and non-empty `removeGroup` (allowing empty groups to delete freely), thread `appIcon` into `SecondaryBarPane`/`GroupRow.itemImage` (`<= 20 × 20 pt`), and add EN/VI strings plus Retina snapshot samples.

## Rejected alternatives

- **Duplicating image scaling/backdrop heuristics in `SecondaryBarPanel`**: risks drift from `WellChipLayout` / `WellPictureImageCache` / `ZoneWellTheme` and mutates shared cached `NSImage` instances.
- **Flipping `alwaysShow` default to `true`**: would abruptly change `HIDE-06` auto-expansion behavior for existing users without explicit opt-in.
- **Posting control-repair drags directly inside `ClickDelegator`**: bypasses `LayoutController`'s single serialized drag queue and `DragSafety` lifecycle.

## Consequences

- `SecondaryBarPanel` matches Menu Bar strips in Retina sharpness (`<= 220 × 26 pt`), adaptive indigo contrast, and interactive affordances without regressing `QuickSearchPanel` (`<= 20 × 20 pt`) or event/XPC safety invariants (`ADR-FURL-2026-11-09-001`, `ADR-FURL-2026-11-10-003`).
- Multi-display Macs check the clicked display's own notch/width instead of the main display's, hover-opened bars dismiss automatically `350 ms` after leaving both bar and panel, and out-of-order dividers self-heal ahead of delegated clicks.

## Confirmation

`NookBarCoreTests` (`SecondaryBarLayoutTests`, `BarMembersTests`, `RoomCheckTests`, `NookBarSettingsTests`), `NookBarUITests` (`SecondaryBarPanelTests`, `QuickSearchPanelTests`, `SecondaryBarControllerTests`, `PointerRevealControllerTests`, `ClickDelegatorTests`, `LayoutControllerTests`, `ZonesControllerTests`, `OwnItemsControllerTests`, `SecondaryBarPaneTests`, `StringCatalogTests`), `make check`, `make build`, `make release`, `make sign-check CONFIG=Release`, `make lock-check`, `make snapshots`, `make smoke`, `agk run decision-log check`, independent V3 `code-reviewer`, and owner check via `make run DRAGS=post`.

## Revisit when

AppKit changes `NSGlassEffectView` material metrics across future macOS releases or `SecondaryBarPanel` adds interactive in-panel group reordering.
