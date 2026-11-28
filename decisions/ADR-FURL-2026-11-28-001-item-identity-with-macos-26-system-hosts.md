---
id: ADR-FURL-2026-11-28-001
status: accepted
date: 2026-11-28
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ItemIdentity.swift", "NookBarKit/Sources/NookBarCore/LockedItems.swift", "NookBarKit/Sources/NookBarCore/MenuBarReading.swift", "NookBarKit/Sources/NookBarCore/LayoutSaveGate.swift", "NookBarKit/Sources/NookBarCore/ArrangementPlanner.swift", "NookBarKit/Sources/NookBarCore/RuleRecords.swift", "NookBarKit/Sources/NookBarUI/IconChecks.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-06-001]
superseded-by:
refs: ["owner option cards 2026-11-28: macOS 26 branches run only on macOS 26 and know Control Center by bundle ID (Chỉ bật trên macOS 26)", SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-06-001, ADR-FURL-2026-11-26-006, "docs/specs/nookbar-v1.md HIDE-12, HIDE-18, HIDE-19, PERF-06"]
---

# Items are named by the bundle that lists them and their name, system items stand aside, nothing saves a position, and on macOS 26 Control Center's and SystemUIServer's items go by identifier alone

## Rule

Key an item by the bundle whose Accessibility lists it: one item by identifier or bundle, several by identifier, description, title. MenuBarAgent's items, and on macOS 26 Control Center's and SystemUIServer's with no unique identifier, are system items. Never save a temporary key or key by process.

## Context

ADR-FURL-2026-11-06-001 named items from S0's reading of this Mac on macOS 27 (2026-11-04): each item is listed under the app that owns it, yet only 2 of 10 items had a name; seven apps showed one item each, five of them unnamed, and `com.apple.MenuBarAgent` showed three unnamed groups, the clock, Control Center and the indicators that come and go. Since macOS 26 Control Center owns every status item window, and on macOS 27 the Window Server draws the bar, so the window owner says nothing about whose item it is. On 2026-11-06 the owner chose to name an app's only item by its bundle and to set MenuBarAgent's items aside.

On macOS 26 there is no MenuBarAgent: Control Center and SystemUIServer list Apple's own items, among them the clock and Control Center, which macOS does not let move (HIDE-12). Their descriptions and titles are localized or change with the item's state (a battery's percentage, a sound level), so a key built from them would change from one reading to the next. On 2026-11-26 agy's uncommitted work made such items system items on every macOS, which on macOS 27 changed keys that layouts and shortcuts had saved, with no record. The review of 2026-11-28 (SPEC-FURL-2026-11-28-001) found it, and the owner chose that macOS 26 branches run only on macOS 26. No macOS 26 Mac was read: the macOS 26 rule rests on that assumption, and the unit tests read made-up macOS 26 bars.

## Decision

- NookBar's own items go by the accessibility identifier NookBar sets, with the prefix `com.lucasvu-labs.nookbar.`, never by their process or bundle.
- Another app's item takes the bundle identifier of the app whose Accessibility lists it. When that app lists exactly one item, its key is `<bundle>/<identifier>` if the item has an identifier, else the bundle alone: titles and descriptions change, and nothing else needs telling apart. When it lists several, the key is `<bundle>/<name>`, the name being the identifier, else the description, else the title; a title that changes gives a new key.
- Names are trimmed, in Unicode NFC, without control, format or line and paragraph separator characters, and cut so that the whole key is at most 256 characters. Two items of one app with the same name, an app with several unnamed items and an item with no bundle get a temporary key, which has no saved form.
- MenuBarAgent's items are system items: never in an arrangement, never dragged or saved, and never in the way of saving.
- On macOS 26 alone (`LockedItems.macOS26Rules`, the running system's major version below 27), when `com.apple.controlcenter` or `com.apple.systemuiserver` lists several items, each goes by its identifier alone, never its description or title. One without an identifier, or two that share one, are system items, known by position and locked (HIDE-12). That app's only item keeps its key, as on any macOS. Control Center's only item without an identifier, keyed by the bundle alone, is locked there too. Other apps keep the rules above. On macOS 27 and later nothing in this item applies, and every key is as ADR-FURL-2026-11-06-001 made it.
- A rule or a Quick Search entry that waits for a key of those two apps, while the reading holds a system item of that app, treats it as "may be this item", not as gone.
- A reading becomes a layout only when every other item has a stable key, NookBar's items were found, the reading is complete, the main display's bar is on screen, recording is not paused, nothing is being arranged, and the set of items, system items included, has not changed for 25 s, since macOS 27.2 kept laying the bar out for about 21 s after an item came or went.
- When an app moves between one and several items its key changes form, so the planner puts its items in the zone of that app's known key instead of the new-item zone.

## Rejected alternatives

- Names only, as HIDE-18 was first written: 2 of 10 items on this Mac had one, so layouts would never be saved.
- MenuBarAgent's items known only by position: they are always there, so they would block saving for good.
- The window owner or process of an item, as on macOS 14 and 15: Control Center or the Window Server owns them all.
- The bundle alone for an app's only item even when it has an identifier: the identifier survives the app adding a second item, the bundle alone does not.
- Control Center's and SystemUIServer's rules on every macOS (agy's first version): on macOS 27 they changed saved keys, such as SystemUIServer's only item gaining its state-dependent description.
- Temporary keys for those two apps' unnamed items on macOS 26: they are always there, so, like MenuBarAgent's, they would block saving for good.

## Consequences

- On this Mac (macOS 27) every key is unchanged from ADR-FURL-2026-11-06-001, so saved layouts, profiles, rules and shortcuts keep matching (INV2 of SPEC-FURL-2026-11-28-001).
- NookBar cannot arrange or hide MenuBarAgent's items: the clock, Control Center, Now Playing and the privacy indicators stay where macOS puts them, and the dividers of slice 4 must keep them visible. On macOS 26 the same holds for Control Center's and SystemUIServer's items without a unique identifier.
- An app that adds a second item changes the key of its first; the planner keeps its zone, and a profile saved before still names the bundle alone.
- On macOS 26 a key that an earlier build saved as `<bundle>/<description or title>` for one of those two apps no longer matches; a rule waiting for it waits, and a profile does not move the locked item. NookBar has not shipped, so no saved file holds one (Q1 of SPEC-FURL-2026-11-28-001).

## Confirmation

`ItemIdentityTests` (S0's reading of this Mac, names, duplicates, and the macOS 26 rules with `macOS26: true`, a reading on macOS 27 unchanged), `LockedItemTests`, `RuleLogTests` (RULE-15 waits for a system item on macOS 26), `LayoutSaveGateTests` (every hold reason, the 25 s settle time with a system item) and `ArrangementPlannerTests` (temporary keys refused, a key changing form); `TemporaryItemKey` is not `Codable`, which the tests check. Pending: a reading of a macOS 26 Mac's bar through Accessibility, with the bundles, identifiers, descriptions and titles of Control Center's and SystemUIServer's items.

## Revisit when

Accessibility names MenuBarAgent's items, a macOS release lists items under another app than their owner, a reading of a macOS 26 Mac shows Control Center's or SystemUIServer's items named differently than assumed, or slice 3's readings show titles or descriptions changing often enough to churn keys.
