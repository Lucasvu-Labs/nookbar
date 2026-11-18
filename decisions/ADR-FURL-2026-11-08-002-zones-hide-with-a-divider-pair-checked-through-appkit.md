---
id: ADR-FURL-2026-11-08-002
status: superseded
date: 2026-11-08
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Zones.swift", "NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/ControlCheck.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/StatusItemHosting.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-16-002
refs: ["owner option cards 2026-11-08: 'Divider kèm item nối dài', 'Theo màn hình chính', 'AppKit thấy item đã đặt, đúng thứ tự', 'Giữ nguyên vùng, báo trong Settings', 'Sát divider, bên nào cũng được', 'Luôn bật phần nối' (SPEC-FURL-2026-11-08-002)", SPEC-FURL-2026-11-08-002, SPEC-FURL-2026-11-03-003, HIDE-31, HIDE-32, HIDE-17, HIDE-23]
---

# Each zone hides with a divider and an extension, as long as the main display allows, and NookBar checks its own items through AppKit

## Rule

Collapse a zone by growing its divider and an extension that touches it, either way round, to the main display's working length. Never turn NookBar's own items off or on. Make them one after another and read their places only from AppKit's frames; collapse nothing until they are placed and in order.

## Context

S0 (G1) measured on macOS 27.2 that one divider pushes the items on its left by its own length up to about 1200 pt on the 2560 pt display, and macOS drops a longer one; at 1200 pt the item next to it was still drawn at x 781, because the frontmost app's menus ended at x 396. Two 1200 pt dividers in a row hid the item on the left of both on that display, and the 1512 pt built-in display dropped them. Trials of 2026-11-08 with a scratch program's own items found that AppKit reports a status item's real frame once it is placed (x 0 before), keeps a dropped item's old x with its new width, and stops drawing an item that no longer fits; that items made together land in no fixed order while items made one after another each land left of the one before; and that `isVisible` false writes `NSStatusItem VisibleCC <name>` to the app's defaults until the item is removed. A smoke run on 2026-11-08 then showed macOS keeping an extension left of its divider for later launches once two copies with the same autosave names had run together; the pair hid as well either way round. A later smoke run found that an extension turned off and on again comes back where macOS remembers its name: for the names those runs had used, left of the other pair, so no zone could collapse; with fresh names it came back in place every time. Each turn also wrote `NSStatusItem VisibleCC` keys to the app's defaults.

## Decision

- A zone is a pair: its divider and an extension status item. While the zone shows, the divider is 1 pt (9 pt with its line) and the extension stays on at 0 pt, a 16 pt gap; while it is collapsed, both are the working length, so the pair's right item fits and its left item does not, and macOS takes it and everything on its left out of view. NookBar never changes an item's `isVisible` (owner, 2026-11-08).
- The working length follows the display AppKit puts NookBar's items on: 1080 pt on a 2560 pt display, and for other widths 90 % of 1200 pt times the width over 2560, never above 1200 pt; NookBar lowers it 10 % when an item is dropped, and after five lowerings shows every zone and stops collapsing on that width until it changes or NookBar restarts. A narrower display that may drop the pair is named in Settings, not followed.
- NookBar creates its icon, then the hidden extension, the hidden divider, the always-hidden extension and the always-hidden divider, each once the one before has a frame away from x 0, and checks that each pair touches before a zone grows.
- `ControlCheck` reads the frames, whether each window is drawn and each item's `isVisible`: an item not placed, turned off (the icon, a divider or an extension, as System Settings can do), out of the pairs' order, a pair whose items do not touch, a dropped item, an icon without room and a hidden pair that still shows. NookBar never reads another app for this.

## Rejected alternatives

- One divider per zone, as HIDE-32 first said: on the 2560 pt display the Hidden zone stays in view behind any app with short menus until the concealer, if ever.
- The icon as the extension: the whole gap would become a place to click.
- Turning the extension off while its zone shows, so that it takes no room: macOS put it back where it remembered for its name, which can be away from its divider (as after two copies with the same names, or after a ⌘-drag of the divider), and every turn wrote `NSStatusItem VisibleCC` to the defaults.
- The narrowest display's length: the main display would stop hiding, and NookBar cannot check another display without Screen Recording.
- The first Accessibility scan as the gate for collapsing at launch: a Mac without the grant would never collapse by itself, while AppKit already says where NookBar's own items are.

## Consequences

- NookBar has five status items; each zone that shows has a 16 pt gap beside its divider.
- The planner refuses, and HIDE-19's gate holds with `zonesCollapsed`, a reading that began or ended while a zone was collapsed or changing, which NookBar knows from its own state; the extensions in a reading are NookBar's items and never move.
- Debug and measure builds on a test data folder use autosave names ending in `Test`, so that their items never take a place macOS remembers for NookBar's own.
- NookBar writes no `NSStatusItem VisibleCC` key. An item the user turns off in System Settings stays off, and every zone shows until it is back.

## Confirmation

`ControlCheckTests`, `ZoneLayoutTests`, `DividerLengthTests` and `ZonesControllerTests` check the order, the pairs either way round, the lengths, the lowering and the outcome on a fake menu bar; `make smoke` checks on this Mac that the five items are placed in order, that a collapsed pair leaves its right item against the icon and its left item out of view on the 2560 pt display, and that every quit removes the five items.

## Revisit when

A macOS release changes how long a status item may be or what it does with one that does not fit, the concealer of HIDE-20 is accepted for the build that ships, or a measurement gives the length per display.
