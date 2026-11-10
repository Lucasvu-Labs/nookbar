---
id: ADR-FURL-2026-11-10-003
status: accepted
date: 2026-11-10
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarScanning/**", "NookBarScanner/**", "NookBarKit/Sources/NookBarScannerInterface/**", "NookBarKit/Sources/NookBarPlatform/ScannerClient.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-08-001]
superseded-by:
refs: [SPEC-FURL-2026-11-10-005, BAR-15, SCAN-01, SCAN-02, SCAN-04, SCAN-06, SCAN-07, ADR-FURL-2026-11-09-001, "owner, 2026-11-09: BAR-15 moves to slice 14 with a record that supersedes ADR-FURL-2026-11-08-001 so that NookBarScanner may press ('Xếp vào slice 14')"]
---

# NookBarScanner reads other apps' items, and presses one only for a click that found no room

## Rule

Make every Accessibility call into another app in NookBarScanner, through NookBarScanning alone. It checks its trust first and never prompts. It reads, and presses one item once (AXPress) only for a left click whose reading found that item off the bar. Reads wait 1 s, a press 2.5 s.

## Context

ADR-FURL-2026-11-08-001 put every Accessibility read of another app in the NookBarScanner service and let it only read. Slice 6 then clicked items for the user with tagged events from `EventDragger` (ADR-FURL-2026-11-09-001), which needs the item on the bar: an item that the shown zone still leaves off the bar, under the front app's menus or under the notch ends with a "no room" notice. BAR-15 asks to press such an item through Accessibility instead, and the owner moved it to slice 14 with a record that lets NookBarScanner press (2026-11-09). Finding 23 holds: an item macOS took off the bar entirely is in no reading, so there is nothing to press then.

## Decision

- Everything ADR-FURL-2026-11-08-001 decided for reads stays: NookBarScanning alone calls Accessibility on other apps, inside the NookBarScanner service; it reads its own trust first and never prompts; one grant to NookBar.app covers it; the app waits at most 1 s for a scan and 300 ms for the menus' end.
- The service gains one action, `press`: given a process and the item's identifier, or its title and description when it has none, it finds that one element in the app's extras menu bar and sends AXPress once with a 2 s messaging timeout. It presses nothing when it is not trusted, when no element, or more than one, matches, or when more than 400 ms passed since the app asked, so that no menu opens after the app gave up; it answers with a code (pressed, not found, not trusted, timed out, or the AXError).
- `ClickDelegator` asks for a press only for a left click whose last reading found the item but not on the bar (off it, under the menus or under the notch), with the process of the one running app of that bundle, after a click's last checks (the lease held, NookBar not arranging); the app waits 2.5 s. `pressed` keeps the zone shown and watches the menu as a click does; every other answer shows the no-room notice once, and nothing is retried.
- `ScanBoundaryTests` allows `AXUIElementPerformAction` and `kAXPressAction` in `NookBarScanning/ItemPress.swift` only, and no other Accessibility action, by constant or by string, anywhere.

## Rejected alternatives

- Keep the no-room notice for every item that does not fit (BAR-15 not built): the owner asked for the press.
- Press from the app: NookBar.app would read and act on other apps itself, which ADR-FURL-2026-11-08-001 moved out of it so that a hung app cannot freeze NookBar.
- Press any element the app names: one action on one item, for one kind of click, keeps the service's reach as small as before.

## Consequences

- A right click that has no room still shows the notice (no AXShowMenu).
- An app whose AXPress returns only once its menu closes answers `timed out` after 2 s while its menu is open; the owner's check of slice 14 sees how real apps answer.
- The XPC contract gains a call; an older NookBarScanner without it never ships alone, since the service is inside the app.

## Confirmation

`ItemPressTests` (the match, the answers, nothing pressed without trust or a single match), `ClickDelegatorTests` (a press only for a left click that found the item off the bar, the menu watch after `pressed`, the notice otherwise), `ScanBoundaryTests` (the action only in the press file), and the owner's check on a crowded bar.

## Revisit when

macOS lists items it takes off the bar, offers a supported way to open a status item's menu, or another feature needs an action on another app.
