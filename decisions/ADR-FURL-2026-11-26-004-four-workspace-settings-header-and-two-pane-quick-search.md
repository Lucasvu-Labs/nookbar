---
id: ADR-FURL-2026-11-26-004
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/SettingsSection.swift", "NookBarKit/Sources/NookBarUI/SettingsModel.swift", "NookBarKit/Sources/NookBarUI/SettingsWindowController.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/Snapshots.swift", "docs/specs/nookbar-v1.md", "docs/architecture.md", "README.md"]
supersedes: []
superseded-by:
refs: ["owner option cards 2026-11-28 (SPEC-FURL-2026-11-28-001)", SPEC-NOOKBAR-2026-11-26-001, SPEC-FURL-2026-11-28-001, SETT-01, SETT-02, SEARCH-01, SEARCH-03, SEARCH-04, AUTO-04]
---

# Organize Settings into four top workspaces and expand Quick Search into a 680 pt two-pane palette with Inspector

## Rule

Map SettingsSection raw values into four top workspaces (studio, look, automation, system), picked with ⌘1–⌘4, sections cycled with ⌃Tab, in a 760 x 540 window; render a non-empty Quick Search as a 680 pt two-pane palette (380 pt list, 299 pt inspector, >= 196 pt body).

## Context

NookBar's previous `680 × 460` Settings window used an 11-row left `NavigationSplitView` sidebar and `QuickSearchPanel` used a single-column `560 pt` list—two structural patterns shared closely with older menu bar utilities. In `SPEC-NOOKBAR-2026-11-26-001`, the owner selected `Nook Studio Workspace`: a 4-workspace top header + sub-section pill bar in Settings and a 2-pane Raycast/Spotlight-inspired `QuickSearchPanel` with a live right-hand Inspector card, while preserving 100% compatibility for persisted `SettingsSection` keys and `nookbar://settings?section=` deep links.

## Decision

- **4-workspace `SettingsWorkspace` top navigation (`R2`, `U2`, `D1`)**:
  - Add `SettingsWorkspace: String, CaseIterable, Sendable` (`studio`: `menuBar`, `secondaryBar`, `widgets`; `look`: `appearance`, `profiles`; `automation`: `rules`, `shortcuts`; `system`: `general`, `permissions`, `advanced`, `about`) in `NookBarCore` while keeping all 11 `SettingsSection` cases and raw values unchanged.
  - Expose `workspaces`, `workspace`, `sections(in:)`, and `selectWorkspace(_:)` on `SettingsModel`, filtering workspaces and sub-sections against `model.sections` so partial controller configurations never navigate to unavailable panes, and preserving `selection` when re-selecting the current workspace.
  - Replace `NavigationSplitView` in `SettingsWindowController` (`760 × 540 pt` default, `>= 600 × 400 pt` minimum) with `SettingsWorkspaceHeader` (top workspace bar + sub-section pill bar) over the active pane. The header draws the buttons `SettingsModel.workspaceButtons` and `sectionButtons` give, and `Snapshots.describe(_:settings:)` writes the same buttons as `workspace:` and `section:` lines.
  - Keyboard and VoiceOver (R6 of SPEC-FURL-2026-11-28-001): in the Settings window (`SettingsWindow.performKeyEquivalent`), ⌘1 to ⌘4 pick a workspace that has a section here, and ⌃Tab and ⌃⇧Tab move to the next and previous section of the current workspace, wrapping inside it, with macOS's default keyboard settings. VoiceOver reads the workspaces as a group named Workspaces and the sections as one named Sections, each button by its name and the current one selected; each workspace button's help names its shortcut. The current section pill is drawn in the primary colour with a semibold label and a primary-based border, so it does not hang on the accent's hue.
- **2-pane `680 pt` `QuickSearchPanel` with `QuickSearchInspectorView` (`R5`, `D4`)**:
  - Widen `QuickSearchPanel` to `680 pt` (`16 pt` `NSGlassEffectView` corners). When `rows` is non-empty, enforce `max(visibleRows * 42, 196) pt` body height split into a `380 pt` `QuickSearchList`, a `1 pt` vertical `paneDivider`, and a `299 pt` `QuickSearchInspectorView` displaying the selected item's icon/picture, title, app subtitle, its app's name as subtitle only when it differs from the title (never a bundle ID), optional `Zone` row (hidden when `nil`), optional `Shortcut` row (hidden when `nil`), each row one VoiceOver element with its label and value and the icon left out, its colours resolved in its own appearance, and `Open Menu` (`onActivate(.left)`) / `Right-Click` (`onActivate(.right)`) buttons; keep full-width notices when `rows` is empty and preserve IME marked-text protection (`hasMarkedText()`).

## Consequences

- Settings opens as a focused `760 × 540` Studio window with at most 4 top-level workspaces and 2–4 contextual pills per workspace, while every saved `settings.json` `selectedSection` and `nookbar://settings?section=<name>` link continues working without migration.
- Quick Search surfaces rich item context and mouse/button affordances alongside sub-40 ms keyboard navigation without activating NookBar.

## Rejected alternatives

- Collapsing `SettingsSection` itself from 11 cases to 4 cases: breaks persisted `selectedSection` values in `settings.json` and external `nookbar://settings?section=` automation links (`AUTO-04`).
- Keeping a single-column `560 pt` search list: omits direct `Open Menu` / `Right-Click` Inspector actions and retains cramped single-pane proportions.

## Confirmation

`SettingsSectionTests`, `CommandTests`, `SettingsModelTests`, `SettingsWindowTests` (⌘1–⌘4, ⌃Tab wrapping, the header's buttons following the selection), `QuickSearchPanelTests` (the inspector's text, VoiceOver and appearance), `QuickSearchControllerTests`, `UIBoundaryTests`, `make check`, `make smoke`, and `make snapshots`. Pending: the owner's VoiceOver pass over the header (R6.c of SPEC-FURL-2026-11-28-001), since tests cannot read SwiftUI's accessibility tree in-process.

## Revisit when

New top-level feature panes join `SettingsSection` or `QuickSearchPanel` adds inline shortcut recording inside `QuickSearchInspectorView`.
