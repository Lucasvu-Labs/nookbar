---
id: ADR-FURL-2026-11-26-005
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ControlRepair.swift", "NookBarKit/Sources/NookBarCore/StyleEvents.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/StyleController.swift", "NookBar/NookBarRuntime.swift", "docs/architecture.md", "docs/behavior.md"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-26 21:20 A1: Sửa triệt để cả 2 lỗi", "owner option card 2026-11-28: Giữ cả hai, sửa an toàn", SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-17-004, ADR-FURL-2026-11-24-002, ADR-FURL-2026-11-25-002, HIDE-01, HIDE-23, HIDE-31, SCAN-08, STYLE-09]
---

# Tuck an item stranded between Hidden's extension and NookBar's icon, and read the bar again when a trusted reading lacks NookBar's items

## Rule

Tuck items a user ⌘-dragged, or a profile keeps in Hidden, from between Hidden's extension and the icon: once per stranded episode, from a full reading, while idle and at rest, 3 times per 10 min, own budget. Pills read again (3 times, 300 ms) only when a trusted reading lacks NookBar's drawn items.

## Context

On 2026-11-26, with NookBar's controls trimmed to 1 pt while shown (ADR-FURL-2026-11-25-001) and their lines off by default, the owner saw two bugs on this Mac's two displays (macOS 27.2, the 2560 pt external display and the 1512 pt notched MacBook display):

1. An item the user ⌘-dragged just left of NookBar's icon, between Hidden's extension and the icon, stayed in view when Hidden collapsed. Hidden's divider, filler and extension still touched each other, so the order check (`ControlCheck`) read them in order and the filler check (`ControlRepair.fillerMisplaced`) saw nothing wrong, and no repair ran.
2. While macOS moved the menu bar between displays, or while the screenshot tool ran, a settled scan answered with Control Center's three items alone and none of NookBar's. Split Bar and Pills took that reading, so the right capsule wrapped only those three items until a later scan.

The owner chose to fix both (card A1, 2026-11-26 21:20). agy's first version counted system, locked and temporary items, which NookBar can never move back; hid an item the profile keeps in Visible; ran during Focus Mode, Clean Setup, an unsettled layout or a locked profile; kept firing on a state it could not fix; ran a repair before every arranging job, Restore and profile switches included; marked every new item in Hidden as placed when it recorded the profile; and its Pills guard never accepted a reading while an app's scan stayed incomplete, so Pills froze. The review of 2026-11-28 (SPEC-FURL-2026-11-28-001) found these; the owner chose to keep both fixes and make them safe (card, 2026-11-28).

## Decision

- **Which items are stranded (`ControlRepair.itemsBetweenHiddenExtensionAndIcon`).** The items between Hidden's extension and NookBar's icon in a reading where the extension is left of the icon; of them, only those NookBar can move (with an arrangement key) count. System, locked and temporary items there are left alone.
- **When NookBar tucks them (`LayoutController.noteReading`).** It queues one repair of its controls, which moves Hidden's pair right of the items, only when all of these hold: no tuck was tried in this stranded episode; at least one stranded item; NookBar's zones may be arranged and show; the reading is complete, holds NookBar's items, and the main display's bar is on screen; nothing runs or waits; drags may be posted and are not recorded; no Focus Mode or Clean Setup; the layout is settled, both by HIDE-22's flag and by HIDE-19's decision on the reading (a tuck starts only on a reading the gate would record, so not in the 25 s after the item set changed nor while an item is known only by its place); the profile in use is not locked; every stranded item is one the user ⌘-dragged there this session (one the reading after `ScanTrigger.userDrag` shows in the gap while the last complete reading that saw the gap, Hidden collapsed or not, did not, so an item an app's relaunch left there stays the profile's) or one the profile in use keeps in Hidden; the mouse and the menus are at rest (`DragSafety`); and fewer than 3 tucks ran in the last 10 minutes, counted apart from the repairs of out-of-order controls.
- **One try per episode.** The episode ends only when a full reading shows nothing NookBar can move between the extension and the icon, the tuck's own last reading included; a tuck that did not land is not tried again before that.
- **New items are placement's.** A new item in the gap is left to the placement of new items, which moves it to the zone chosen for them; after a tuck NookBar records the arrangement with any new items still unplaced. A bar that still shows an item known only by its place records nothing (ADR-FURL-2026-11-28-001).
- **No other path drags the controls first.** Restore, a profile switch, placing new items and every other job plan from the bar as it is; Fix Order runs as before, guarded by Accessibility alone.
- **Pills and Split Bar (`StyleController`).** When a trusted reading holds none of NookBar's items while they are drawn (`expectsOwnItemInReading`, true while the zones controller lists NookBar's spans), the pills keep their frames and read the bar again, up to 3 times 300 ms apart per episode, logging `Scan style-read-again: … (n of 3)`; the fourth reading is used, whatever it holds. Every other reading, an incomplete one included, is used at once. Turning Split Bar or Pills on still asks for a live reading.

## Rejected alternatives

- Calling the gap out of order (`ControlCheck.Placement.outOfOrder`): a Mac without Accessibility could then never collapse Hidden (ADR-FURL-2026-11-08-002).
- A repair before every arranging job (agy's first version): it dragged the controls before Restore and profile switches, against what those jobs plan.
- Tucking every item in the gap: a new item belongs to the zone chosen for new items, and an item the profile keeps in Visible that its app put there on relaunch would be hidden.
- Refusing every incomplete or ownless reading until a later one (agy's first version): Pills froze for good on a bar where an app never answers.
- Clearing the frames before each live reading: an empty frame flashes before NookBarScanner's reply.

## Consequences

- An item the user drops just left of the icon, or one the profile keeps hidden, goes behind Hidden once, while the bar and the user are at rest; a bar in order, a mode, a locked profile or a busy mouse is never dragged.
- A tuck that macOS refuses is not fought: NookBar waits for the user or the next episode.
- Pills ride out a reading that lost NookBar's items for at most about 1 s, and the log says when they did.

## Confirmation

`ControlRepairTests`; `LayoutControllerTests` R1.a to R1.h of SPEC-FURL-2026-11-28-001 (a user drag, a profile's Hidden item, a new item placed, items NookBar cannot move, a mode, a locked profile, an unsettled layout, a busy mouse, one try per episode, a drag while collapsed, no repair before a profile switch or Restore, the budget apart, an incomplete reading, a hidden main bar, a copy that records drags and one without Accessibility, Fix Order in a recording copy; a healthy bar over ten readings; the 25 s settle hold; an unrelated ⌘-drag after a relaunch, seen by a full or a collapsed reading; two tucks in a row; a tuck whose bar holds a position-only item); `StyleControllerTests` R2.a to R2.c and R12, the zone change's morph when another reading comes first; `make check`, `make build`, `make smoke`.

## Revisit when

macOS changes where a ⌘-drag lands next to a status item, or how `AXExtrasMenuBar` reports items while the bar moves between displays.
