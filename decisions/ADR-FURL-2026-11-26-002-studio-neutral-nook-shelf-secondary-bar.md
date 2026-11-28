---
id: ADR-FURL-2026-11-26-002
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPane.swift", "NookBarKit/Sources/NookBarUI/SettingsWindowController.swift", "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings", "NookBar/NookBarRuntime.swift", "NookBar/NookBarSnapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "README.md"]
supersedes: [ADR-FURL-2026-11-17-006]
superseded-by:
refs: ["owner option cards 2026-11-28 (SPEC-FURL-2026-11-28-001)", SPEC-NOOKBAR-2026-11-26-001, SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-26-007, ADR-FURL-2026-11-19-002, ADR-FURL-2026-11-17-001, ADR-FURL-2026-11-17-004, ADR-FURL-2026-11-25-002, BAR-01, BAR-02, BAR-03, BAR-04, BAR-06, HIDE-03, HIDE-06, HIDE-09, HIDE-29, SETT-04]
---

# Style SecondaryBarPanel as a neutral glass shelf with 16 pt corners and group separators, and keep its Retina, hover and repair rules

## Rule

Render SecondaryBarPanel items 1:1 (<= 220 x 26 pt) on neutral glass with 16 pt corners and group separators, text at 4.5:1 on a style colour, opt-in alwaysShow with 350 ms hover dismissal, RoomCheck per display, repair .outOfOrder before leasing, and guard non-empty group removal.

## Context

`ADR-FURL-2026-11-17-006` styled `SecondaryBarPanel` with an indigo `CAGradientLayer` (`12 pt` corners) matching the earlier indigo zone strips. Under `SPEC-NOOKBAR-2026-11-26-001`, the owner selected a neutral frosted `Nook Shelf` aesthetic (`16 pt` continuous corners, glass with a neutral slate or white tint when no `MenuBarStyle` colour is active, hover and press pills in the accent colour, and `1 pt` vertical separators before `ItemGroup` cells) while preserving every Retina sizing, `alwaysShow`, `350 ms` hover dismissal, `RoomCheck` projection, and pre-click control-repair guarantee.

## Decision

- **Studio Neutral `Nook Shelf` backdrop & `ItemGroup` separators (`R4`, plus `ADR-FURL-2026-11-17-006` Retina sizing)**:
  - Keep `SecondaryBarLayout.widest = 220 pt`, `rowHeight = 26 pt`, `"App – Item"` tooltips, `WellPictureImageCache.shared` `.copy()` decoding (`<= 20 × 20 pt` in `QuickSearchRowView` and `GroupRow`), and opposing-polarity-only contrasting backing.
  - Raise `SecondaryBarContentView.cornerRadius` to `16 pt` and replace the default indigo gradient with `NSGlassEffectView` (`.regular`) tinted neutral slate on a dark backdrop or white on a light one, with slate or white stops and a hairline border, when `styleLook` is `nil` or `.none`. With an active `MenuBarStyle`, mirror its fill and border; a solid, gradient or tinted-glass colour is drawn at the alpha `StyleContrast.readable` gives, at least the shelf's own (0.72, or 0.55 for a glass tint), so small white or black text keeps 4.5:1 over a black or a white desktop, and the shelf's labels are then opaque (R11 of SPEC-FURL-2026-11-28-001). Cell hover and press pills use the system accent colour: Cobalt with the default Multicolor accent, the user's own accent otherwise. Insert a `1 pt × 16 pt` vertical separator (`secondary-bar.group-separator`) before any non-leading `ItemGroup` cell (`item.key.ownItem?.kind == .group`).
- **Opening and closing (ADR-FURL-2026-11-26-007)**:
  - The window's own alpha fades: in over 0.24 s while it slides 16 pt down, out over 0.15 s while it glides 8 pt up and ignores the mouse. `present` during the fade takes it back from where it is, and the fade's late end never closes a shelf opened again (`transitionGeneration`).
- **Opt-in `alwaysShow` mode & `350 ms` hover dismissal (carried from `ADR-FURL-2026-11-17-006`)**:
  - Preserve `SecondaryBarSettings.alwaysShow` (default `false`) and `350 ms` auto-dismissal (`CloseReason.hoverExited`) once the pointer exits both menu bar and panel.
- **Multi-display `RoomCheck`, pre-click `.outOfOrder` repair, and Groups guard (carried from `ADR-FURL-2026-11-17-006`)**:
  - Project `RoomCheck` frames and `menusEnd` onto the clicked target display before checking its notch, run `LayoutController.repairControlsAndWait()` in `ClickDelegator` when `!canArrange && isOutOfOrder`, and require `OwnItemsController.dragRefusal()` before removing group members or non-empty groups.

## Consequences

- `SecondaryBarPanel` reads as a calm, native `Nook Shelf` card with clear visual separation before custom `ItemGroup` clusters and no indigo tint; a user with a neutral accent such as Graphite gets grey hover pills, faint on the light shelf.
- All `1:1` Retina fidelity, hover dismissal, multi-display room checks, and delegated-click self-repair rules hold intact.

## Rejected alternatives

- Retaining an indigo glass tint on default `macOSLook` bars: perpetuates the Bartender Bar visual association rejected by the owner.

## Confirmation

`SecondaryBarLayoutTests`, `BarMembersTests`, `RoomCheckTests`, `SecondaryBarPanelTests` (the drawn tint is a slate, not indigo; Studio Cobalt keeps its text at 4.5:1; a reopening during the fade), `StyleValuesTests` (`StyleContrast.readable` on every preset), `SecondaryBarControllerTests`, `PointerRevealControllerTests`, `ClickDelegatorTests`, `OwnItemsControllerTests`, `make check`, `make smoke`, and `make snapshots`.

## Revisit when

AppKit revises `NSGlassEffectView` material APIs or `SecondaryBarPanel` adds inline drag-and-drop group editing.
