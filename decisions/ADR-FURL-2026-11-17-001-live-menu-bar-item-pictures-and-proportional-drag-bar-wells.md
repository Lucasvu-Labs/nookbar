---
id: ADR-FURL-2026-11-17-001
status: accepted
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarPictures.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-17 (A1, A2, A3)", "owner feedback 2026-11-17 (horizontal single-row scroll)", SPEC-FURL-2026-11-17-001, BAR-02, HIDE-01, SETT-01, ADR-FURL-2026-10-21-002, ADR-FURL-2026-11-08-003]
---

# Auto-enable live menu bar item pictures with Screen Recording, capture system items cleanly, and render proportional drag-and-drop bar strips

## Rule

Auto-enable `itemPictures` once Screen Recording is granted unless manually disabled (`itemPicturesChosen`), isolate the `Menubar` window with display fallback, keep `systemPictures` out of `ItemKey` maps, and render proportional horizontal zone strips with unified drag-and-drop.

## Context

Owner testing on macOS 27.2 (`26B123`) surfaced two coupled UX gaps in Settings › Menu Bar:
1. `make run` Debug sessions launch with `RecordingDragger` (`ADR-FURL-2026-11-08-003`), which disabled all item drags and dimmed chips while the explanatory notice scrolled out of sight at the top of the pane, and nested `.dropDestination` handlers on individual chips gave no insertion caret.
2. `SecondaryBarSettings.itemPictures` stayed `false` even after Screen Recording was granted (`BAR-02`), `MenuBarPictures` baked desktop wallpaper behind icons via `SCScreenshotManager.captureImage(in:)` and skipped macOS `.system` items, and `ZoneWellsView` squished wide telemetry items (such as Sensor Monitor sensor strings) into `22×22` squares inside `38×34` tiles while rendering every macOS system item identically as a generic locked box. On 2026-11-17, the owner approved A1, A2, and A3 via option cards.

## Decision

- **Auto-enable without overriding user opt-out (`itemPicturesChosen: Bool?`)**: Keep JSON schema backward compatible by encoding `itemPicturesChosen` only when set via the toggle; auto-enable `itemPictures` on `noteReading`, `reloadSettings()`, and live Screen Recording grants (`NookBarRuntime`) whenever `itemPicturesChosen != true`, without ever prompting for permissions (`ADR-FURL-2026-11-07-001`).
- **Two-hook `MenuBarPictures` with isolated `systemPictures` and contrast protection**: Try `SCContentFilter(desktopIndependentWindow:)` on Window Server's `Menubar` window at `mainMenuWindow` level, verify transparent backdrop + visible foreground pixels, trim transparent horizontal padding (`trimHorizontalTransparentBounds`), and fall back to `SCDisplay` excluding NookBar windows via `MenuBarCapture.ownWindows` (then `SCScreenshotManager.captureImage(in:)`). Store positional `.system` captures in `SecondaryBarController.systemPictures` separate from `pictures[ItemKey]` so `BAR-02` never leaks unnamed/system items to Secondary Bar or Quick Search, and add `ItemPicture.needsContrastingBacking(darkAppearance:)` so `SecondaryBarCell` and `QuickSearchRowView` keep transparent glyphs legible across Light and Dark appearance.
- **Single-row scrollable horizontal bar strips and unified in-process `DropDelegate`**: Redesign `ZoneWellsView` into `38 pt`+ single-row horizontally scrollable strips (`ScrollView(.horizontal)` + `HStack`, never wrapping rows per owner feedback on menu-bar-utility behavior) sized proportionally by `WellChipLayout` (`18...220 pt` width by image aspect ratio at `20 pt` content height) with `ZoneWellTheme` adaptive contrast, inline `unavailableNotice` precedence banner right above the wells (omitting redundant static `.recordsDrags`/`.locked` notices from `ArrangementNotices` when wells are visible), `.system` lock badge on fallback tiles without pictures, and `.onDrag` (`UTType.utf8PlainText` with `.ownProcess` visibility + `WellDragSession`, no `Info.plist` edit) paired with `WellDropDelegate` + `WellDropTarget` insertion caret calculation (`Makefile` `run` stops the previous Debug copy so `DRAGS=post` takes effect cleanly).

## Consequences

- Existing users upgrading with `"itemPictures": false` and Screen Recording granted automatically see live menu bar item previews (including trimmed wide telemetry readouts and positional macOS system items in a non-wrapping horizontal strip) without losing explicit manual opt-out support (`itemPicturesChosen = true`).
- Debug builds retain the `RecordingDragger` safety guard (`make run DRAGS=post` stays owner-only) while surfacing the exact reason inline directly above the drag strips when item dragging is unavailable.
- Transparent `Menubar` window crops preserve wallpaper-free glyph legibility in Light and Dark appearance across Settings, `SecondaryBarPanel`, and `QuickSearchPanel`.

## Rejected alternatives

- Flipping `SecondaryBarSettings.itemPictures` `Codable` default directly to `true`: misses existing `settings.json` files already containing `"itemPictures": false` alongside granted Screen Recording and breaks schema backward compatibility checks.
- Mixing positional `.system` items into `[ItemKey: ItemPicture]`: violates `BAR-02` identity isolation and risks leaking system items into Secondary Bar or Quick Search.
- Removing `RecordingDragger` default from `make run`: violates `ADR-FURL-2026-11-08-003` safety boundaries (`make run DRAGS=post` stays owner-only).

## Confirmation

Unit and integration tests (`NookBarSettingsTests`, `SecondaryBarLayoutTests`, `MenuBarPicturesTests`, `SecondaryBarControllerTests`, `SecondaryBarPanelTests`, `QuickSearchPanelTests`, `MenuBarWellsTests`, `WellDropTargetTests`, `UIBoundaryTests`, `LogPrivacyTests`), `make strings-check`, `make decision-check`, `make check`, `make build`, `make release`, `make smoke`, `make snapshots`, and independent V3 `code-reviewer`.

## Revisit when

Window Server changes how `Menubar` composites transparency on a future macOS release or if NookBar removes the Debug recording safety default.
