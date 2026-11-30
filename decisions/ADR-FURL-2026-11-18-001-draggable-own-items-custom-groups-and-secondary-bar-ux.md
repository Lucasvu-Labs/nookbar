---
id: ADR-FURL-2026-11-18-001
status: accepted
date: 2026-11-18
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ItemIdentity.swift", "NookBarKit/Sources/NookBarCore/Arranging.swift", "NookBarKit/Sources/NookBarCore/ArrangementDrop.swift", "NookBarKit/Sources/NookBarCore/ArrangementPlanner.swift", "NookBarKit/Sources/NookBarCore/ItemDrag.swift", "NookBarKit/Sources/NookBarCore/ProfileRules.swift", "NookBarKit/Sources/NookBarCore/OwnItems.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/PointerReveal.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/ZoneWells.swift", "NookBarKit/Sources/NookBarUI/ZoneWellsView.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPane.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "docs/behavior.md"]
supersedes: []
superseded-by:
refs: ["owner option-card approval 2026-11-18: Recommended A1-A3 (Public-API menu bar manager parity roadmap, per-Profile own-item placement)", SPEC-FURL-2026-11-18-001, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-09-001, ADR-FURL-2026-11-17-006, ADR-FURL-2026-11-17-007, HIDE-01, HIDE-03, HIDE-32, BAR-04, BAR-05, BAR-06, BAR-07, BAR-11, BAR-14, BAR-16, PROF-01]
---

# Arrange user spacers, groups, and widgets per profile via ItemIdentity.arrangementKey, run hidden own items internally, and support horizontal menu-bar swipes

## Rule

Key user spacers, groups, and enabled widgets in `Arrangement` via `ItemKey.ownItem` (`ItemIdentity.arrangementKey`) while keeping `stableKey == nil` for `.own`, run hidden own items internally without `CGEvent`, and support `>= 2 pt` horizontal swipes in `PointerReveal`.

## Context

Full-featured macOS menu bar managers let users drag spacers, custom item groups, and action widgets directly inside zone strips per profile, style spacers (`8...80 pt` with visual dividers), customize group icons/labels/hover/member order, filter or expand `Always Hidden` inline inside the Secondary Bar, right-click chips or the menu bar icon for quick actions, and swipe horizontally with two fingers on the menu bar. Previously, NookBar treated `.own` items as non-planner elements that users could only move manually via `⌘`-drag on the real menu bar, capped spacers at four presets (`8/16/24/32 pt`), fixed group symbols to `square.stack`, and ignored horizontal `scrollingDeltaX`.

On 2026-11-18 (`SPEC-FURL-2026-11-18-001`, option cards A1–A3), the owner approved completing public-API menu bar manager parity across a 3-slice roadmap and storing own-item zone/slot positions per `Profile`.

## Decision

- **Per-Profile own-item identity (`ItemKey.ownItem` & `ItemIdentity.arrangementKey`)**:
  - Represent active `OwnItemKind` (`spacer`, `group`, `widget` with `isEnabled == true`, excluding NookBar's five `ControlItem`s) in `Arrangement` as `com.lucasvu-labs.nookbar/<kind>.<uuid>` (`ItemKey.ownItem`, `isOwnItem`) exposed through `ItemIdentity.arrangementKey`, while keeping `ItemIdentity.stableKey == nil` for every `.own` item so third-party-only subsystems (`ClickDelegator`, `NotchCheck`, per-item `Shortcuts`, `MenuBarPictures`) never target NookBar's own items.
  - Extend `Arrangement.applying(.move)`, `ArrangementDrop.edits`, `ArrangementPlanner`, `ItemDrag` (`ownItemSpans`), `ProfileTargets` (`observed` preservation on switch/Focus Mode/Clean Setup), `LayoutController` (`rows(in:)`, `removeOwnItemKey` pruning across `ProfileSet`), and `ZoneWellsModel`/`WellPalette` so spacers, groups, and widgets drop directly into any zone slot (`spacerToPlace == false` when `acceptsItems == true`, retaining `spacerToPlace` fallback when `!acceptsItems`).
- **Backwards-compatible `OwnItems` customization (`schemaVersion = 1`)**:
  - Clamp `Spacer.width` continuously to `8...80 pt` rounded (`16 pt` fallback) and add `SpacerStyle` (`blank`, `line`, `dot`) rendered by `OwnStatusBarItem`.
  - Extend `ItemGroup` with validated `symbol` (`ItemGroup.symbols`), `showsName`, `showsBadge` (`buttonTitle(present:)`), `opensOnHover` (using `MenuBarSettings.hoverDelay` via `OwnStatusBarItem` hover tracking), and `moveMember` (`customOrder`).
  - Extend `Widget` with `isEnabled` (removing `NSStatusItem` while keeping the record and autosave slot when `false`), `WidgetTemplate`, and `runWidget`.
- **Chip & status-item context menus (`ZoneWellsModel.makeContextMenu` & `StatusItemController.QuickActions`)**:
  - Provide delegated `Click in Menu Bar` / `Right-Click in Menu Bar`, `Keep Visible in Focus Mode`, `Group` assignment submenu, and `Shortcut…` on `.item` chips; style/run/enable/configure/delete actions on `.spacer`/`.group`/`.widget` chips; and `QuickActions` (`Show/Hide Hidden Items`, `Show/Hide Always Hidden Items`, `Secondary Bar`, `Quick Search…`, conditional `Restore Layout`) on NookBar's status-item menu.
- **Secondary Bar inline controls, internal own-item activation, style sync, and auto-dismiss**:
  - Exclude `.spacer` and disabled widgets from `SecondaryBarController` cells while surfacing hidden `ItemGroup` and `Widget` items as SF Symbol + badge cells that switch to the group inline or run the widget action directly without touching `ClickDelegator` or `CGEvent`.
  - Add inline `Always Hidden` expansion, `All`/group filter pills, `MenuBarStyle` tint/border synchronization (keeping adaptive indigo Liquid Glass when `fill == .none`), and `350 ms` pointer-exit auto-dismiss when `MenuBarSettings.autoCollapse` is on and the pointer has entered `SecondaryBarPanel` (paused while `notice != nil` or `ClickDelegator.isClicking`).
- **Horizontal two-finger menu-bar swipe (`PointerReveal`)**:
  - Extend `PointerReveal.Gesture.scroll(deltaX:deltaY:)` and `MenuBarPointerMonitor` so when `revealOnScroll == true` and `abs(deltaX) > abs(deltaY)`, `deltaX <= -2` reveals `Hidden`, `deltaX >= 2` collapses `Hidden`, and `< 2` is ignored, preserving vertical `deltaY` behavior under the `400 ms` `ScrollGate`.

## Rejected alternatives

- Changing `Arrangement` element wire types in `profiles.json`: breaks backward compatibility with `schemaVersion = 1` files and `ProfileTransfer` exports when `"com.lucasvu-labs.nookbar/<kind>.<uuid>"` is already a valid `ItemKey`.
- Exposing `.own` items through `ItemIdentity.stableKey`: would cause `ClickDelegator`, `NotchCheck`, and per-item hotkeys to post synthetic clicks or notch drags at NookBar's own status items.

## Consequences

- Users can drag, drop, reorder, and save spacers, groups, and widgets per profile directly in `Settings › Menu Bar` with zero schema migration, activate hidden groups/widgets from the Secondary Bar without synthetic `CGEvent`s, and swipe horizontally on the menu bar without Input Monitoring.

## Confirmation

`OwnItemsTests`, `ArrangementPlannerTests`, `ArrangementDropTests`, `ItemDragTests`, `ProfileRulesTests`, `BarMembersTests`, `PointerRevealTests`, `OwnItemsControllerTests`, `PointerRevealControllerTests`, `MenuBarWellsTests`, `LayoutControllerTests`, `StatusItemControllerTests`, `SecondaryBarControllerTests`, `SecondaryBarPanelTests`, `SecondaryBarPaneTests`, `UIBoundaryTests`, `ScanBoundaryTests`, `agk run decision-log check --strict`, and full V3 gates.

## Revisit when

macOS introduces a public per-profile status-item arrangement API or changes `NSEvent.scrollingDeltaX` sign conventions.
