---
id: ADR-FURL-2026-11-26-001
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBar/Assets.xcassets/AccentColor.colorset/Contents.json", "NookBar/Assets.xcassets/AppIcon.appiconset/**", "docs/brand/nookbar-logo.svg", "docs/brand/nookbar-icon-1024.png", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/MenuBarPictures.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "README.md"]
supersedes: [ADR-FURL-2026-11-17-003]
superseded-by:
refs: ["owner option cards 2026-11-28 (SPEC-FURL-2026-11-28-001): rewrite the claims to match, keep the approved Studio design", SPEC-NOOKBAR-2026-11-26-001, SPEC-FURL-2026-11-28-001, HIDE-01, HIDE-07, BAR-02, SETT-01, ADR-FURL-2026-11-17-001, ADR-FURL-2026-11-25-002]
---

# Adopt the Apple Cobalt brand and lay Settings › Menu Bar out as a Live Bar card over two zone cards on slate strips

## Rule

Use the Cobalt accent (#0071E3, dark #1B6FD8), 1:1 ItemPicture crops above 24 pt, and a Live Bar card over Hidden and Always Hidden cards on 46 pt slate strips with 3:1 edges; dim locked items to 48 % without padlocks and forbid locked-tail drops.

## Context

On 2026-11-26 (`SPEC-NOOKBAR-2026-11-26-001`), the owner asked to replace NookBar's royal indigo palette (`#5550EF` / `#7E80FF`) and its three stacked zone strips over a bottom `Add` section, which looked like older menu bar utilities, with a Studio Neutral and Apple Cobalt identity in line with LucasVu Labs' other Mac apps, keeping every Retina capture, drag and locked-tail rule of ADR-FURL-2026-11-17-003.

The review of 2026-11-28 (`SPEC-FURL-2026-11-28-001`) found that white text on the dark accent `#3898FF` read at 2.96:1, accent text on a 14 % accent tint at 3.3 to 3.9:1 in Light Mode, and the strips' edges in Dark Mode at about 1.5:1 against their card, where the indigo strips had about 4:1; that the cards were titled by Studio names the rest of the app never uses; and that two rules of ADR-FURL-2026-11-17-003, the New items badge and the fallback icons, were dropped from this record. The owner chose on 2026-11-28 to keep the approved design and adjust the colours that fail.

## Decision

- **Brand (R1 of SPEC-NOOKBAR-2026-11-26-001, R11 of SPEC-FURL-2026-11-28-001).** `AccentColor.colorset` is `#0071E3` in Light Mode and `#1B6FD8` in Dark Mode, so white text on the accent reads at 4.70:1 and 4.87:1. `docs/brand/nookbar-logo.svg`, `docs/brand/nookbar-icon-1024.png` and the 10 `AppIcon.appiconset` PNGs carry the Cobalt brand, with no royal indigo or purple left. White text sits only on the opaque accent (the Add button, the Add palette's pills, the New items badge); text on an accent tint is the primary colour. A colour the user picks in System Settings is theirs.
- **1:1 Retina crops (carried from ADR-FURL-2026-11-17-003).** `ItemPicture` records `pointScale`; `MenuBarPictures` crops a transparent `Menubar` capture taller than `24 * scale` pixels along one shared vertical ink band (`alpha >= 8`, at least `2 * scale` margin and `24 * scale` height, the raw height when no frame has ink), so every icon keeps one baseline; chips and drag previews are sized by `WellChipLayout` (`trackContentHeight = 26`, `fallbackSquare = 22`) at their exact `1:1` `pointScale` size when it fits.
- **The Live Bar card and the two zone cards (R3 of SPEC-NOOKBAR-2026-11-26-001, R7 of SPEC-FURL-2026-11-28-001).** With a full reading, a full-width card titled Visible holds the active profile's badge (its name, and "Locked" with a lock when the profile is locked) and `+ Add`, whose palette (Spacer, Group, Widget) opens upward, away from the Visible strip; the strip is trailing-aligned (`.defaultScrollAnchor(.trailing)`) with `New items` right before the locked tail, and the separate `Add` section at the bottom is gone (the profile section stays when there is no full reading). Below it, Hidden (left) and Always Hidden (right) sit side by side, each titled by its zone's name with `Nook Pocket` and `Vault` as captions, and each card counts menu bar items only, never NookBar's spacers, groups, widgets or New items. The strips are `46 pt` high, `12 pt` round, on slate tracks (`WellStripColors`) whose edge stands at 3:1 or more against the card in both appearances, `85 %` / `80 %` and 1.5 pt with Increase Contrast, and the accent while a drag is over them.
- **New items and fallback icons (carried from ADR-FURL-2026-11-17-003).** The `New items` badge is compact, `26 pt` high and bordered, on the opaque accent; an item with no picture shows a frameless fallback icon that keeps its `.template` rendering on light and dark strips.
- **Locked items and the locked tail (carried from ADR-FURL-2026-11-17-003).** `WellChip.Kind.locked(ItemKey)` and `.system` chips are drawn at `0.48` opacity with no padlock, no drag and no context menu, and carets and drops inside or after `ZoneWellsModel.trailingLockedStart(in:)` are refused (`DropProposal(operation: .forbidden)`, `performDrop` false, `drop(_:in:before:)` rejecting `before` past the tail).

## Consequences

- Settings › Menu Bar reads as a stage over two zone cards, Studio Neutral with a Cobalt accent, not menu-bar-utility's indigo strips, while every name in it matches the rest of the app.
- 1:1 Retina capture, chip drags and the locked right-hand system tail hold unchanged; `SecondaryBarPanel` and `QuickSearchPanel` keep `BAR-02`'s separate system pictures.
- A user with a light accent of their own (yellow, for one) gets white text on it at about 1.5:1; NookBar does not override the user's choice.
- In Dark Mode the accent `#1B6FD8` keeps white text at 4.87:1 but stands only about 2.4 to 2.9:1 against the window and card backgrounds, under the 3:1 graphics take. So no choice rests on the accent alone: a chosen tile or card also turns its title semibold and carries the selected trait (`SPEC-FURL-2026-11-28-001`, review finding fx-49). A brighter accent for graphics only would need the owner's word.

## Rejected alternatives

- Keeping three stacked indigo strips with a separate `Add` section at the bottom: visually indistinguishable from older menu bar utilities's arrangement pane.
- Keeping `#3898FF` as the dark accent: white text on it reads at 2.96:1.
- Darkening the light accent too: the owner picked `#0071E3`, and primary text on its tint reads well.

## Confirmation

`MenuBarPicturesTests`, `ZoneCardTests` (menu bar items counted, the profile badge, strip edges at 3:1 and 4.5:1 with Increase Contrast), `WellDropTargetTests`, `StyleValuesTests` (`accentVariantsCarryWhiteText`), `BrandIconTests` (no purple in the icon PNGs), `UIBoundaryTests`, `StringCatalogTests`, `make check`, `make smoke`, and `make snapshots` (English and Vietnamese pictures read).

## Revisit when

Window Server changes menu-bar capture geometry, macOS alters fixed right-hand system item behaviour, or the owner changes the brand.
