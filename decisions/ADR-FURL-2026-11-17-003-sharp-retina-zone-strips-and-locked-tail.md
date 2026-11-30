---
id: ADR-FURL-2026-11-17-003
status: superseded
date: 2026-11-17
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarPictures.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-26-001
refs: ["owner option cards A1 and A2 2026-11-17: trailing Visible strip alignment with New items before locked tail, translucent 46 pt indigo strip theme, dimmed ~48% locked items without lock badge and blocked locked-tail drops", SPEC-FURL-2026-11-17-003, HIDE-01, HIDE-07, BAR-02, SETT-01, ADR-FURL-2026-11-17-001, ADR-FURL-2026-11-17-002]
---

# Crop Menubar captures along a shared vertical baseline, size chips 1:1 on Retina, style indigo zone strips with trailing Visible layout, and block locked-tail drops

## Rule

Record `pointScale` on `ItemPicture` with a shared vertical ink crop above 24 pt, render 46 pt indigo strips at 1:1 Retina scale (trailing `Visible` with `New items` before locked items), dim locked items to 48% without padlocks, and forbid drops inside/after the locked tail.

## Context

Side-by-side inspection against owner screenshots on macOS 27.2 surfaced two remaining clarity and usability gaps in Settings › Menu Bar (`ZoneWellsView`) after `ADR-FURL-2026-11-17-002`:
1. `MenuBarPictures` trimmed only transparent horizontal edges, leaving full `30–33 pt` (`60–66 px`) menu bar chrome padding above and below each glyph, while `WellChipLayout.trackContentHeight` forced every icon into `20 pt`, shrinking icons and text to `~60%` native size with fractional downsampling blur inside matte `38 pt` left-aligned strips alongside bulky `New items` pills and template fallback icons tinted black in Light appearance.
2. `.system` captures drew at `100%` opacity (indistinguishable from movable items) or carried coarse padlock overlays when pictureless, `LockedItems` with stable identifiers were omitted instead of locked, and `WellDropTarget` / `WellDropDelegate` allowed insertion carets between or after macOS's immovable right-hand `Control Center` and `Clock` region. On 2026-11-17, the owner approved options `A1` and `A2` via option cards.

## Decision

- **Shared vertical baseline trim and 1:1 Retina scaling**:
  - Extend `ItemPicture` (`NookBarCore/Ports.swift`) with `pointScale: Double? = nil`.
  - In `MenuBarPictures` (`NookBarPlatform/MenuBarPictures.swift`), record `pointScale: scale`, and when a transparent `Menubar` window capture exceeds `24 * scale` pixels tall (`> 48 px` at `2×`), compute one unified vertical ink slice (`alpha >= 8`, minimum `2 * scale` margin, minimum `24 * scale` height, falling back to original `rawPart` height when all frames lack ink) across all items and system captures so every icon shares one horizontal baseline without outer menu-bar padding.
  - Raise `WellChipLayout.trackContentHeight` to `26.0` (`fallbackSquare = 22.0`), prefer exact `1:1` `pointScale` point dimensions in both `size(for:chipWidth:trackContentHeight:)` and `dragPreviewSize(for:pointScale:)` whenever natural height fits within `trackContentHeight`, and update `ChipView`'s outer height to `WellChipLayout.trackContentHeight`.
- **Translucent indigo strip UI and trailing `Visible` alignment (`A1`, `A2`)**:
  - Increase `ZoneWell` strip height to `46 pt` (`12 pt` radius, `8 pt` spacing) with a translucent indigo vertical gradient + subtle luminous top highlight (`darkTrack == true`) and frosted indigo-tinted light chrome (`darkTrack == false`), compact bordered `New items` badge (`26 pt`), clean frameless fallback icons respecting `.template` rendering for Light/Dark strips, right-aligned `Visible` layout via measured width + `.defaultScrollAnchor(.trailing)`, and `New items` pushed immediately before `Visible`'s trailing locked tail (keeping `Hidden` / `Always Hidden` leading).
- **Dimmed locked items without padlock badge and locked-tail drop refusal (`A2`)**:
  - Add `WellChip.Kind.locked(ItemKey)` (keeping `LockedItems` visible via `pictures[key]`) and `WellChip.isImmovableSystemItem`, keeping `isDraggable == false` and omitting drag overlays and `ChipMenu`.
  - Render `.system` and `.locked` chips cleanly at `0.48` opacity with no `lock.fill` badge, add `ZoneWellsModel.trailingLockedStart(in:) -> Int?`, add `WellDropTarget.isOverLockedTail(at:in:lockedFrom:)` and `lockedFrom` clamping on `WellDropTarget.insertion`, refuse `DropProposal(operation: .forbidden)` / `performDrop -> false` when hovering at or right of `lockedMinX` (for items, `New items`, and `Spacer` while leaving empty strips and left-of-tail positions droppable), and reject explicit `before > trailingLockedStart` in `ZoneWellsModel.drop(_:in:before:)`.

## Consequences

- Icons in Settings › Menu Bar (including telemetry readouts, app icons, template symbols, `Control Center`, and `Clock`) render at sharp `1:1` Retina proportions inside `46 pt` indigo menu-bar strips that reflect actual right-aligned macOS ordering while preserving horizontal scrolling on overflow.
- Users cannot initiate drags from, open context menus on, or drop items into or past macOS's immovable right-hand system tail.
- `SecondaryBarPanel` and `QuickSearchPanel` retain `BAR-02` isolation (`systemPictures` separate) and gain cleaner baseline framing from uniform vertical bar cropping.

## Rejected alternatives

- Trimming transparent vertical rows independently per item: inflates small square symbols taller than text readouts and breaks menu-bar baseline alignment across adjacent chips.
- Retaining padlock overlays on system chips or keeping `New items` pinned on the left of `Visible`: rejected by owner option card selections `A1` and `A2`.

## Confirmation

Unit and integration tests (`MenuBarPicturesTests`, `MenuBarWellsTests`, `WellDropTargetTests`, `SecondaryBarPanelTests`, `QuickSearchPanelTests`, `UIBoundaryTests`, `StringCatalogTests`), `make decision-check`, `make check`, `make build`, `make release`, `make sign-check CONFIG=Release`, `make lock-check`, `make smoke`, `make snapshots` (EN/VI PNG visual inspection), and independent V3 `code-reviewer`.

## Revisit when

Window Server alters menu-bar screenshot layout or macOS changes right-side fixed system item constraints.
