---
id: ADR-FURL-2026-11-09-001
status: superseded
date: 2026-11-09
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarScannerInterface/NookBarScannerProtocol.swift", "NookBarKit/Sources/NookBarScanning/AppMenusRead.swift", "NookBarKit/Sources/NookBarPlatform/ScannerClient.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-19-002
refs: [SPEC-FURL-2026-11-09-007, ADR-FURL-2026-11-08-001, ADR-FURL-2026-11-08-002, ADR-FURL-2026-11-08-003, BAR-03, BAR-13, BAR-15, HIDE-06, HIDE-29, "owner's standing word of 2026-11-08: 'làm hết đi em', no option cards", "owner option cards 2026-11-09: 'Chấp nhận' (Q12 and Q15 of SPEC-FURL-2026-11-09-007)"]
---

# NookBar clicks a hidden item with one tagged click from EventDragger, after showing its zone through a lease

## Rule

Post a delegated click only from EventDragger: one tagged down and up, no modifier flags, at the centre of a stable-keyed item that a reading after a lease shows on the main menu bar; only with Accessibility, never from tests or recording builds. Keep the lease until no pop-up menu shows.

## Context

Slice 6 adds the secondary bar, which lists the items of collapsed zones; clicking one there must open that item's menu in the menu bar, where a collapsed zone keeps it out of view and out of Accessibility (finding 23). S0's G4 opened the helper's menu with a tagged click and with AXPress, and saw both `kAXMenuOpenedNotification` (46 to 147 ms) and a window at the pop-up menu level (67 to 173 ms) after it. G10 saw items slide across the bar during the 220 ms spring of a collapse (finding 27). ADR-FURL-2026-11-08-001 keeps NookBarScanner read-only, and ADR-FURL-2026-11-08-003, still proposed, lets only `EventDragger` post events, as tagged left mouse ⌘-drags.

## Decision

- `EventDragger` also posts a delegated click: a move to the item's centre, 30 ms, a check that the pointer is still there and no button is down, the button down and, 30 ms later, up, with no modifier flags whatever keys the user holds, then a move back to where the pointer was; every event carries `SyntheticEvent.tag`. Once the button is down, its release is always posted.
- `ClickDelegator` refuses first what posts nothing (Accessibility, `CGPreflightPostEventAccess`, a copy that records, NookBar's items not placed or out of order, NookBar moving items, a `DragSafety` block that does not pass), and `EventDragger` refuses a click while one of its drags is under way. It then shows the item's zone through a lease of `ZonesController` (Always hidden shows Hidden with it), at once and without the spring, without changing the zones the user chose; reads the bar again, the first reading at once and each next one 100 ms after the reply before, starting readings only within 0.5 s of the zone settling and at least two; and clicks only an item that reading shows on the main display's menu bar, right of the front app's menus and outside the notch.
- The lease lasts until the window list shows no window at the pop-up menu level: up to 8 s for one to show, then while one shows up to 60 s more, closed after two reads 200 ms apart without one. Auto-collapse waits for leases; a collapse the user asks for ends every lease; quitting ends them with NookBar's items removed.
- NookBarScanner gains one more read, the right edge of the front app's menus (`kAXMenuBarAttribute` and its children's frames), which the room check of HIDE-06 and the click use. The read checks the service's trust first and changes nothing.
- It changes three other records without editing them. ADR-FURL-2026-11-08-003's Rule allows only tagged left mouse ⌘-drags; EventDragger now also posts these clicks. ADR-FURL-2026-11-08-001's Decision says the contract carries one request and one reply; it now carries this second read, and that record's Rule (Accessibility calls into other apps only in NookBarScanner, trust first, no prompt, reads only, the app waits at most 1 s) is unchanged. ADR-FURL-2026-11-08-002's Consequences say NookBar has five status items; it keeps those five in their order and checks, and the user's spacers, group buttons and widgets come from `layout.json`.

## Rejected alternatives

- AXPress from NookBarScanner (BAR-15): NookBarScanner would act on another app's element, which ADR-FURL-2026-11-08-001 forbids, and an item out of view is not in a reading to press (finding 23). The owner decides it later (Q1 of the slice spec).
- `kAXMenuClosedNotification` to end the lease: an observer on another app belongs in NookBarScanner, which would need a run loop and a channel back to the app; G4 saw the window list say the same.
- Showing the zone with the spring before the click: items slide through the middle of the bar during it (finding 27).
- Clicking from the last reading taken before the lease: the item is out of view until the zone shows, and its place moves as the zone opens.
- A second poster for clicks: two files would post events, and `ScanBoundaryTests` keeps it to one.

## Consequences

- A delegated click moves the pointer for about 60 ms and puts it back.
- A popover that is not a window at the pop-up menu level loses its lease after 8 s, and the zone collapses under it.
- Debug and measure builds refuse every delegated click as recording, so `make smoke` and `make measure` post none; the real path is checked by unit tests with an injected poster and by a check the owner watches.
- A crash in the 30 ms a click holds the button leaves it down until the next real click, as for a drag.

## Confirmation

`EventDraggerTests` (a click's events are tagged and carry no modifier flags; a hand on the mouse presses nothing), `ClickDelegatorTests` (refusals post nothing and lease nothing; no click without the item in a reading after the lease; the lease ends on every path), `ZonesControllerTests` (a lease shows its zone without changing the zones chosen; the user's collapse ends leases), `MenuWatchTests`, `AppMenusReadTests` and `ScannerClientTests`; `ScanBoundaryTests` keeps posting to `EventDragger.swift`; `make smoke` fails when a copy logs a posted delegated click.

## Revisit when

The owner's watched check shows a menu or popover that the window list does not see, the owner allows NookBarScanner to press (BAR-15), the concealer of HIDE-20 replaces the zones, or a macOS release changes how tagged clicks reach status items.
