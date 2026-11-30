---
id: ADR-FURL-2026-10-22-003
status: superseded
date: 2026-10-22
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/MenuBarReader.swift", "NookBarKit/Sources/NookBarUI/NookBarModel.swift", "NookBarKit/Sources/NookBarCore/MenuBarItem.swift"]
supersedes: []
superseded-by: ADR-FURL-2026-11-06-001
refs: ["2026-10-22 item-identity port plan"]
---

# NookBar finds its own items and names others without relying on the owning process, and saves a layout only when every item has a stable name

## Rule

Find NookBar's own status items by window name, accessibility identifier or AppKit's position once it is real, never by process. Name other items through Accessibility, and save a layout only when no item is known by its position alone.

## Context

On macOS 26 Control Center owns every status item window, NookBar's included, so the window server's owner process no longer tells whose item a window is. AppKit reports NookBar's own windows at one placeholder spot until Control Center has placed them, then at their real positions. Window names (the items' autosave names) need Screen Recording access; item names need Accessibility, through Control Center's extras menu bar. Without either, items Control Center hosts can only be told apart by position, which changes whenever they move.

## Decision

- `StatusItemMatcher.findControls` takes NookBar's items from windows named after their autosave names, then from elements with NookBar's accessibility identifiers, then from AppKit when its three positions differ.
- `NookBarModel.start` scans again a few times shortly after launch until NookBar's items are found.
- Items Control Center hosts take the element's identifier or title as their name. `MenuBarScan.identitiesAreStable` is false while any of them has only a position, and then the active profile is not updated and new items are not moved.
- Hiding and showing never depend on any of this: the dividers' lengths work without permissions.

## Rejected alternatives

- Match by owner process as on macOS 14 and 15: every item on macOS 26 would belong to Control Center.
- Use private window-server calls to read the real owner: they are undocumented and can change with any release (ADR-FURL-2026-10-21-002 keeps private calls behind one adapter with a public fallback).
- Save positional IDs anyway: a profile would then point at the wrong items after the first move.

## Consequences

- On macOS 26 without Accessibility, NookBar hides and shows its zones but shows every other item as "Control Center" and does not save layouts; the Menu Bar settings say why.
- With Accessibility, names come from Control Center's Accessibility tree, which this change could not check on a Mac without that access.

## Confirmation

`StatusItemMatcherTests` cover finding controls by name, by identifier and from AppKit, refusing AppKit's placeholder, naming hosted items and filtering other managers' dividers; `SettingsAndCommandTests` checks `knowsZones`. A live run on macOS 26.6 without permissions found NookBar's items at the window server's positions on the second scan.

## Revisit when

Apple documents a way to read a status item's owner on macOS 26, or a live check with Accessibility shows Control Center names items differently.
