---
id: ADR-FURL-2026-11-06-001
status: superseded
date: 2026-11-06
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ItemIdentity.swift", "NookBarKit/Sources/NookBarCore/LayoutSaveGate.swift", "NookBarKit/Sources/NookBarCore/ArrangementPlanner.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-10-22-003]
superseded-by: ADR-FURL-2026-11-28-001
refs: ["owner option card 2026-11-06: 'Item duy nhất theo bundle; item hệ thống để riêng'", SPEC-FURL-2026-11-06-001, SPEC-FURL-2026-11-03-003, "docs/specs/nookbar-v1.md HIDE-18, HIDE-19, PERF-06"]
---

# Items are named by the bundle that lists them and their name, MenuBarAgent's items stand aside, and nothing saves a position

## Rule

Key another app's item by the bundle of the app whose Accessibility lists it: its only item by identifier or the bundle alone, several by identifier, description, then title. MenuBarAgent's items are system items. Never save a temporary key or tell items apart by process.

## Context

Since macOS 26 Control Center owns every status item window, and on macOS 27 the Window Server draws the bar, so the window owner says nothing about whose item it is (ADR-FURL-2026-10-22-003, proposed). S0 read this Mac's bar through Accessibility on 2026-11-04: each item is listed under the app that owns it, yet only 2 of 10 items had a name. Seven apps showed one item each, five of them unnamed, and `com.apple.MenuBarAgent` showed three unnamed groups: the clock, Control Center and the indicators that come and go. Keyed by names alone, as HIDE-18 was written, NookBar could never save a layout on this Mac. On 2026-11-06 the owner chose to name an app's only item by its bundle and to set MenuBarAgent's items aside.

## Decision

- NookBar's own items go by the accessibility identifier NookBar sets, with the prefix `com.lucasvu-labs.nookbar.`, never by their process or bundle.
- Another app's item takes the bundle identifier of the app whose Accessibility lists it. When that app lists exactly one item, its key is `<bundle>/<identifier>` if the item has an identifier, else the bundle alone: titles and descriptions change, and nothing else needs telling apart. When it lists several, the key is `<bundle>/<name>`, the name being the identifier, else the description, else the title; a title that changes gives a new key.
- Names are trimmed, in Unicode NFC, without control, format or line and paragraph separator characters, and cut so that the whole key is at most 256 characters. Two items of one app with the same name, an app with several unnamed items and an item with no bundle get a temporary key, which has no saved form.
- MenuBarAgent's items are system items: never in an arrangement, never dragged or saved, and never in the way of saving.
- A reading becomes a layout only when every other item has a stable key, NookBar's items were found, the reading is complete, the main display's bar is on screen, recording is not paused, nothing is being arranged, and the set of items, system items included, has not changed for 25 s, since macOS 27.2 kept laying the bar out for about 21 s after an item came or went.
- When an app moves between one and several items its key changes form, so the planner puts its items in the zone of that app's known key instead of the new-item zone.

## Rejected alternatives

- Names only, as HIDE-18 was written: 2 of 10 items on this Mac had one, so layouts would never be saved.
- MenuBarAgent's items known only by position: they are always there, so they would block saving for good.
- The window owner or process of an item, as on macOS 14 and 15: Control Center or the Window Server owns them all.
- The bundle alone for an app's only item even when it has an identifier: the identifier survives the app adding a second item, the bundle alone does not.

## Consequences

- On this Mac all seven apps' items get stable keys, so slice 3 can save layouts once the bar settles.
- NookBar cannot arrange or hide MenuBarAgent's items: the clock, Control Center, Now Playing and the privacy indicators stay where macOS puts them, and the dividers of slice 4 must keep them visible.
- An app that adds a second item changes the key of its first; the planner keeps its zone, and a profile saved before still names the bundle alone.

## Confirmation

`ItemIdentityTests` (S0's reading of this Mac, names, duplicates), `LayoutSaveGateTests` (every hold reason, the 25 s settle time with a system item) and `ArrangementPlannerTests` (temporary keys refused, a key changing form) in `NookBarCoreTests`; `TemporaryItemKey` is not `Codable`, which the tests check.

## Revisit when

Accessibility names MenuBarAgent's items, a macOS release lists items under another app than their owner, or slice 3's readings show titles or descriptions changing often enough to churn keys.
