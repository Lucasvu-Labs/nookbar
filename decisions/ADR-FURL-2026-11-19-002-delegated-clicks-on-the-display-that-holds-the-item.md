---
id: ADR-FURL-2026-11-19-002
status: accepted
date: 2026-11-19
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/EventDragger.swift", "NookBarKit/Sources/NookBarUI/ClickDelegator.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/IconHash.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarScannerInterface/NookBarScannerProtocol.swift", "NookBarKit/Sources/NookBarScanning/AppMenusRead.swift", "NookBarKit/Sources/NookBarPlatform/ScannerClient.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-09-001]
superseded-by:
refs: ["owner option card 2026-11-19: 'Cho phép (Recommended)', a click may land on the menu bar of the display that holds the item", "owner option card 2026-11-19: 'Báo rõ, không kéo gì (Recommended)'", SPEC-FURL-2026-11-19-004, SPEC-FURL-2026-11-19-003, ADR-FURL-2026-11-10-003, ADR-FURL-2026-11-08-003, ADR-FURL-2026-11-16-002, BAR-03, BAR-13, BAR-15, HIDE-06, HIDE-29]
---

# NookBar clicks a hidden item with one tagged click from EventDragger, on the menu bar of the display that holds it

## Rule

Only EventDragger posts a delegated click, with Accessibility, never in tests or recording builds: one tagged down and up, no modifiers, at the centre of a stable-keyed item a reading after a lease shows clear on its display's bar while NookBar's icon is there. Keep the lease until no menu shows.

## Context

ADR-FURL-2026-11-09-001 let a delegated click land only on the main display's menu bar.

On 2026-11-19 the owner used two displays: the 2560 pt LG as the main display, and the 1512 pt built-in display with its notch to its right. Since macOS 26, Control Center moves the status item windows to the menu bar of whichever display is in use (finding 37).

From the built-in display's secondary bar, every item read there was off the main display's bar, so no click was ever posted. The fallback press of ADR-FURL-2026-11-10-003 either found no item to press or opened no menu (log, 11:24:26 to 11:25:09).

The owner chose "Cho phép (Recommended)": a click may land on the menu bar of the display that holds the item.

## Decision

Every part of ADR-FURL-2026-11-09-001 holds as restated here. Only the display a click may land on changes, and two outcomes are added.

- **The click.** `EventDragger` posts a delegated click:
  - a move to the item's centre, 30 ms, and a check that the pointer is still there and no button is down;
  - the button down and, 30 ms later, up, with no modifier flags whatever keys the user holds;
  - a move back to where the pointer was.

  Every event carries `SyntheticEvent.tag`. Once the button is down, its release is always posted.
- **Refusals that post nothing.** `ClickDelegator` refuses first:
  - no Accessibility, or no leave to post (`CGPreflightPostEventAccess`);
  - a copy that records;
  - NookBar's items not placed or out of order;
  - NookBar moving items;
  - a `DragSafety` block that does not pass.

  `EventDragger` refuses a click while one of its drags is under way.
- **The lease and the readings.** `ClickDelegator` shows the item's zone through a lease of `ZonesController` (Always hidden shows Hidden with it), at once and without the spring, without changing the zones the user chose. It then reads the bar: the first reading at once, each next one 100 ms after the reply before, starting readings only within 0.5 s of the zone settling, and at least two.
- **Where the click lands (changed).** A click goes only to an item that a reading shows on the menu bar of the display that holds it (`DelegatedClick.place`), outside that display's notch and right of the front app's menus there:
  - the first display compares the menus' end as read, as before;
  - another display compares it when it lies on that display; otherwise it takes its notch's right edge as the menus' end, or, with no notch, counts the item as under the menus.

  Item pictures (`IconCheck.frame`) follow the same rule.
- **The icon's display (new).** With more than one display, NookBar posts the click only while its icon window's display has the same `DisplayKey` as the item's. When either key is unknown, it posts only on the first display, as before. Otherwise the click ends `noRoom` with no press: ADR-FURL-2026-11-10-003 still presses only an item a reading found with no place, and that record is unchanged.
- **An item macOS left out (new).** When the last reading that worked holds no such item, the click ends `notShown`, with no press. Its notice says the display's menu bar has no room for the item and how to reach it: from the other display's menu bar, or by moving it to Visible in Settings › Menu Bar.
- **The lease.** It lasts until the window list shows no window at the pop-up menu level: up to 8 s for one to show, then while one shows up to 60 s more, and the menu counts as closed after two reads 200 ms apart without one. Auto-collapse waits for leases, a collapse the user asks for ends every lease, and quitting ends them with NookBar's items removed.
- **The menus' end.** NookBarScanner reads the right edge of the front app's menus (`kAXMenuBarAttribute` and its children's frames), which the room check of HIDE-06 and the click use. The read checks the service's trust first and changes nothing.
- **Other records, unchanged by this one.** ADR-FURL-2026-11-08-003's Rule allows only tagged left mouse ⌘-drags; EventDragger also posts these clicks, as ADR-FURL-2026-11-09-001 said. NookBarScanner's contract carries the menus' end read under ADR-FURL-2026-11-10-003.

## Rejected alternatives

- **The main display's bar only (ADR-FURL-2026-11-09-001):** on the built-in display, no item ever got a real click.
- **The press of ADR-FURL-2026-11-10-003 for every item on another display:** the press at 11:25:01 opened no menu, and it cannot reach an item that is in no reading (finding 23).
- **Moving the item next to NookBar's icon with a tagged ⌘-drag, then clicking it:** an item macOS left out has no frame to start a drag from. It would also add a move-back at launch next to HIDE-29 and HIDE-34. The owner chose "Báo rõ, không kéo gì (Recommended)".
- **Projecting the item onto the clicked display, as `RoomCheck.fits` does:** a click must follow the item's real frame, not an assumed layout.
- **A second poster for clicks:** two files would post events, and `ScanBoundaryTests` keeps it to one.

## Consequences

- A delegated click moves the pointer for about 60 ms and puts it back.
- A popover that is not a window at the pop-up menu level loses its lease after 8 s, and the zone collapses under it.
- On a notched display, the notch's right edge stands for the menus' end until probe P4 shows where Accessibility reports it there (Q2 of SPEC-FURL-2026-11-19-004).
- AppleScript, Shortcuts and `nookbar://` links can get the new reason `not-shown`.
- Debug and measure builds refuse every delegated click as recording, so `make smoke` and `make measure` post none. The real path is checked by unit tests with an injected poster and by a check the owner watches (P2).
- A crash in the 30 ms a click holds the button leaves it down until the next real click, as for a drag.

## Confirmation

- **Core tests:**
  - `DelegatedClickTests` and `DelegatedClickOnAnyDisplayTests`: the second display, its notch, the menus' end on another display, and item pictures.
  - `IconHashTests`.
- **UI tests:**
  - `ClickDelegatorTests`: the icon's display, `notShown` with no press, failed scans, reading notes, refusals, the lease ending on every path.
  - `SecondaryBarPanelTests`: the notices in English and Vietnamese.
  - `ZonesControllerTests`, `MenuWatchTests`, `AppMenusReadTests` and `ScannerClientTests`.
- **Guards:** `ScanBoundaryTests` keeps posting to `EventDragger.swift`, and `make smoke` fails when a copy logs a posted delegated click.

## Revisit when

- The owner's watched check shows a menu or popover that the window list does not see.
- Probe P4 shows that an app's menus can pass a notch.
- The concealer of HIDE-20 replaces the zones.
- A macOS release changes how tagged clicks reach status items, or where status items show on several displays.
