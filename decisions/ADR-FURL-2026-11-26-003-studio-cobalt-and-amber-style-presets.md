---
id: ADR-FURL-2026-11-26-003
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Style.swift", "NookBarKit/Sources/NookBarCore/StyleSettings.swift", "NookBarKit/Sources/NookBarCore/StylePills.swift", "NookBarKit/Sources/NookBarCore/Profiles.swift", "NookBarKit/Sources/NookBarCore/ProfileTransfer.swift", "NookBarKit/Sources/NookBarUI/StyleOverlay.swift", "NookBarKit/Sources/NookBarUI/StyleController.swift", "NookBarKit/Sources/NookBarUI/AppearancePane.swift", "NookBarKit/Sources/NookBarUI/ProfilesController.swift", "NookBarKit/Sources/NookBarUI/ProfilesPane.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md", "README.md"]
supersedes: [ADR-FURL-2026-11-18-002]
superseded-by:
refs: ["owner option cards 2026-11-28 (SPEC-FURL-2026-11-28-001)", SPEC-NOOKBAR-2026-11-26-001, SPEC-FURL-2026-11-28-001, STYLE-06, ADR-FURL-2026-11-10-001, ADR-FURL-2026-11-18-001, STYLE-01, STYLE-02, STYLE-03, STYLE-05, STYLE-08, STYLE-09, STYLE-10, PROF-01, PROF-04]
---

# Replace purple style presets with Studio Cobalt and amber Warm Sunset while retaining Split Bar, Notch Blackout, and ProfileAppearance

## Rule

Drive fullBar, splitBar and pills through unified capsule masks (evenOdd shadow cutout) and a notched-only notchBlackoutLayer, ship Cobalt and amber presets with no purple stop whose own colours keep white items at 3:1, and store optional ProfileAppearance on Profile.

## Context

`ADR-FURL-2026-11-18-002` introduced `StylePreset.liquidIndigo`, a purple trailing stop on `StylePreset.warmSunset`, and a purple `StyleFill.defaultSecondColor`. Under `SPEC-NOOKBAR-2026-11-26-001`, the owner replaced all royal indigo/purple defaults with Studio Neutral & Apple Cobalt (`studioCobalt`) and warm amber stops while preserving 100% compatibility for persisted `MenuBarStyle` JSON (`StyleSettings` stores expanded `MenuBarStyle` values rather than preset identifiers) and all `Split Bar`, `Notch Blackout`, and `ProfileAppearance` mechanics.

## Decision

- **Studio Cobalt & amber `StylePreset`s and `StyleFill.defaultSecondColor` (`R1`, `D5`)**:
  - Replace `StylePreset.liquidIndigo` with `StylePreset.studioCobalt` (`fill: .glass(.regular, tint: StyleColor(red: 0, green: 0.443, blue: 0.890, alpha: 0.38))`, `cornerRadius: 10`, `borderWidth: 0.5`, `borderColor: StyleColor(red: 1, green: 1, blue: 1, alpha: 0.28)`, `shadow: true`, `horizontalInset: 6`, `verticalInset: 2`, `layoutMode: .fullBar`).
  - Update `StylePreset.warmSunset` to warm amber-terracotta stops `StyleColor(red: 0.68, green: 0.30, blue: 0.12, alpha: 0.72)` → `StyleColor(red: 0.54, green: 0.20, blue: 0.14, alpha: 0.72)` and `StyleFill.defaultSecondColor` to Cobalt slate `StyleColor(red: 0.14, green: 0.28, blue: 0.46, alpha: 0.6)`. The leading stop was `0.78, 0.36, 0.14` on 2026-11-26; it was darkened on 2026-11-28 because white items over a light wallpaper read at 2.97:1 on it, below the 3:1 of STYLE-06.
- **Contrast (R11 of SPEC-FURL-2026-11-28-001, STYLE-06)**:
  - A preset with a solid or gradient fill keeps white items at 3:1 or more over any wallpaper, and a tinted-glass preset over a dark one. STYLE-06's check draws a glass fill's tint over what the glass shows, the wallpaper or the opaque grey, before it judges the contrast; untinted glass still shows the wallpaper itself. No preset colour, nor the gradient picker's default second colour, is indigo or purple.
- **`StyleLayoutMode`, floating insets, `blackoutNotch`, and `evenOdd` capsule masks (carried from `ADR-FURL-2026-11-18-002`)**:
  - Retain two-way `StyleLayoutMode` (`full-bar`, `split-bar`, `pills`) sync with `StyleSettings.pills`, `horizontalInset` (`0...16 pt`), `verticalInset` (`0...6 pt`), `StyleGeometry.floatingBar` / `splitCapsules`, notched-display-only `notchBlackoutLayer` under `barView`, and `evenOdd` `shadowHost.mask` cutouts on one `StyleOverlayPanel` per styled display.
- **Optional `ProfileAppearance` bundling (carried from `ADR-FURL-2026-11-18-002`)**:
  - Keep optional `ProfileAppearance` (`style`, `layoutMode`) on `Profile` in `profiles.json` and `ProfileTransfer`, applied automatically via `StyleController.applyProfileAppearance` on profile switch.

## Consequences

- All 6 one-click presets (`macOSLook`, `studioCobalt`, `obsidianSplit`, `frostedPills`, `notchStealth`, `warmSunset`) and default gradient pickers align with Studio Neutral & Apple Cobalt with zero migration needed for existing `settings.json` or `profiles.json` files.

## Rejected alternatives

- Retaining `liquidIndigo` or purple gradient defaults: conflicts with the owner's Studio Neutral & Apple Cobalt brand differentiation.

## Confirmation

`StyleValuesTests` (no purple, white items readable on every preset, a glass tint counted), `StyleSettingsTests`, `StyleGeometryTests`, `ProfileTests`, `ProfileTransferTests`, `StyleControllerTests`, `StyleOverlayTests`, `AppearancePaneTests`, `make check`, and `make snapshots`.

## Revisit when

macOS introduces public system APIs for split or floating menu bar chrome.
