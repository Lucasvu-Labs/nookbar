---
id: ADR-FURL-2026-11-18-002
status: superseded
date: 2026-11-18
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Style.swift", "NookBarKit/Sources/NookBarCore/StyleSettings.swift", "NookBarKit/Sources/NookBarCore/StylePills.swift", "NookBarKit/Sources/NookBarCore/Profiles.swift", "NookBarKit/Sources/NookBarCore/ProfileTransfer.swift", "NookBarKit/Sources/NookBarUI/StyleOverlay.swift", "NookBarKit/Sources/NookBarUI/StyleController.swift", "NookBarKit/Sources/NookBarUI/AppearancePane.swift", "NookBarKit/Sources/NookBarUI/ProfilesController.swift", "NookBarKit/Sources/NookBarUI/ProfilesPane.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", "README.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-26-003
refs: ["owner option-card approval 2026-11-18: Recommended A1-A2 (Public-API Menu Bar Style parity)", SPEC-FURL-2026-11-18-002, ADR-FURL-2026-11-10-001, ADR-FURL-2026-11-18-001, STYLE-01, STYLE-02, STYLE-03, STYLE-05, STYLE-08, STYLE-09, STYLE-10, PROF-01, PROF-04]
---

# Render Split Bar, floating insets, and Notch Blackout on one overlay per display, and bundle optional ProfileAppearance on Profile

## Rule

Drive `fullBar`, `splitBar`, and `pills` through unified rounded capsule masks (`evenOdd` shadow cutout) plus a notched-display-only `notchBlackoutLayer` behind Window Server's menu bar, and store optional `ProfileAppearance` on `Profile` applied on profile switch.

## Context

Modern macOS menu bar styling includes a Split Menu Bar mode (two rounded capsules around Apple/frontmost-app menus and visible status items with open wallpaper between them), floating horizontal/vertical bar insets, a Notch Blackout option for notched MacBook displays, 1-click curated style presets, and optional per-profile menu bar styles. NookBar previously offered only a full-bleed bar or per-item pills (`pills: Bool`), with no insets, notch blackout, presets, or per-profile appearance bundling.

On 2026-11-18 (`SPEC-FURL-2026-11-18-002`, option cards A1–A2), the owner approved completing Menu Bar Style parity using NookBar's public-API overlay panels without modifying macOS settings (`STYLE-08`).

## Decision

- **`StyleLayoutMode`, floating insets, and `blackoutNotch` (`Style.swift`, `StyleSettings.swift`, `StylePills.swift`)**:
  - Add `StyleLayoutMode` (`"full-bar"`, `"split-bar"`, `"pills"`) synchronized two-way with `StyleSettings.pills` (reading `"pills"` when `"layoutMode"` is absent and writing both keys back).
  - Add `horizontalInset` (`0...16 pt`), `verticalInset` (`0...6 pt`), and `blackoutNotch: Bool` on `MenuBarStyle`, keeping `isActive` for non-notch paint and adding `paints(hasNotch:)` + `StyleSettings.mayPaint` / `isOn(displays:)` so default settings read no window list and non-notched displays never create an overlay solely for `blackoutNotch`.
  - Compute `StyleGeometry.floatingBar` for inset full bars and `StyleGeometry.splitCapsules` for `.splitBar` (left capsule from `horizontalInset` to `(projectedMenusEnd - overlay.minX) + 8 pt`, right capsule from `(minItemX - overlay.minX) - 8 pt` to `overlay.width - horizontalInset`, clamped 4 pt clear of any notch in local overlay coordinates, merging into one capsule on non-notched displays when the gap is under 12 pt), fed by `MenusEndCache` (`style.menusEndChanged`), `itemsRead`, and `zonesChanged`.
- **Single-window `StyleLookView` rendering (`StyleOverlay.swift`)**:
  - Render `OverlayLook.blackoutNotch` (`style.blackoutNotch && hasNotch`) as an edge-to-edge solid black `notchBlackoutLayer` underneath `barView` (using `0.0` backdrop luminance in `refreshContrast`), and cut `shadowHost.mask` via an `evenOdd` `CAShapeLayer` over full `bounds` whenever `OverlayLook.pills != nil` so shadows under vertically inset capsules are never clipped at `barBottom`.
- **Curated `StylePreset`s and optional `ProfileAppearance` (`Profiles.swift`, `ProfileTransfer.swift`, `StyleController.swift`)**:
  - Offer 6 presets (`macOSLook`, `liquidIndigo`, `obsidianSplit`, `frostedPills`, `notchStealth`, `warmSunset`) via `StyleController.applyPreset`, respecting `.shared` vs `.display(key)` targets (`useMacOSLook` also resets `layoutMode = .fullBar`).
  - Store optional `ProfileAppearance` (`style`, `layoutMode`) on `Profile` in `profiles.json` and `ProfileTransfer` (omitting `"appearance"` when `nil`), with `saveAppearance`/`clearProfileAppearance` on `ProfilesController` and automatic `StyleController.applyProfileAppearance` (setting `shared`, `layoutMode`, `perDisplay = false`) when `activeProfile` switches to a profile with a saved appearance.

## Rejected alternatives

- Spawning two separate `NSPanel` windows per display for `Split Bar`: doubles the number of menu-level windows and Window Server z-order checks when a single masked `StyleOverlayPanel` already renders multiple capsules cleanly.
- Storing profile-to-style mappings in `settings.json` by UUID: breaks on `ProfileTransfer` export/import where imported profiles receive fresh UUIDs.

## Consequences

- Users get Split Menu Bar, floating bar margins, Notch Blackout on notched MacBooks, 1-click presets, and per-profile menu bar looks while keeping one mouse-transparent overlay per styled display and writing zero macOS defaults.

## Confirmation

`StyleValuesTests`, `StyleSettingsTests`, `StyleGeometryTests`, `ProfileTests`, `ProfileTransferTests`, `StyleControllerTests`, `StyleOverlayTests`, `AppearancePaneTests`, `ProfilesControllerTests`, `ProfilesPaneTests`, `UIBoundaryTests`, `agk run decision-log check --strict`, and full V3 gates.

## Revisit when

macOS exposes public appearance APIs for split or floating menu bars.
