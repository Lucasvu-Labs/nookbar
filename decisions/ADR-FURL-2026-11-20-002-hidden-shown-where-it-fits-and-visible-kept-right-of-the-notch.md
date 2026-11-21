---
id: ADR-FURL-2026-11-20-002
status: superseded
date: 2026-11-20
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/SecondaryBar.swift", "NookBarKit/Sources/NookBarCore/NotchCheck.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/LayoutController.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-21-001
refs: ["owner option cards 2026-11-20: LG hiện hết, Mac gọn (Recommended); Duyệt (Recommended) for SPEC-FURL-2026-11-20-003 and this record", SPEC-FURL-2026-11-20-003, HIDE-05, HIDE-06, HIDE-08, BAR-04, ADR-FURL-2026-11-20-001]
---

# Show Hidden on the display in use while it has room, and keep Visible right of the notch

## Rule

Hold Hidden shown on the display NookBar's windows are on while it has room for every Visible and Hidden item, and go back to the user's choice on a display without room. Never hide an item on one display's bar only; fit Visible right of a notch by moving items into Hidden.

## Context

- **What the owner saw.** On 2026-11-20 the owner kept all twelve items in Visible. On the 1512 pt built-in display, the room right of the notch is only 663.5 pt (x 3408.5 to 4072). macOS 27 laid NookBar's icon and two items out left of the notch, and MenuBarAgent drew its » right after it.
- **What NookBar did.** HIDE-08 moved only Visible items whose frames overlap the notch. macOS 27 never leaves an item under the notch: it lays it out left of it. So nothing moved.
- **HIDE-05.** It held Hidden shown only at auto-collapse, and only on a main display wider than 2560 pt. The 2560 pt LG never qualified.
- **One layout, two bars.** Both displays' bars lay out one order and one set of lengths, each in its own room (findings 37 and 38, ADR-FURL-2026-11-20-001). A long item that hides items on the built-in bar alone would leave a blank gap of about 600 pt on the LG's bar.
- **The owner's choice, 2026-11-20.** "LG hiện hết, Mac gọn": everything shows while the LG is in use; while the built-in display is in use, nothing sits left of or under the notch, and the rest opens in the secondary bar, in one row that scrolls.

## Decision

### Hidden held where it fits (HIDE-05)

- **The setting.** Settings › Menu Bar's Show Hidden items on a display with room (`menuBar.showsHiddenWithRoom`) is on by default. Off, HIDE-05 works exactly as before.
- **When NookBar decides.** On, it judges the display holding its windows:
  - at the launch's restore;
  - when a check reads its items in order on a display other than at the last such check;
  - one second after a change of the connected displays;
  - on each full reading;
  - at auto-collapse.
- **What it does.** On a display with room it holds Hidden shown. On one without, the zones go back to the user's choice.
  - The hold never shows Always hidden.
  - It never changes `zonesAtQuit` or a display's record.
- **Room.** With a full reading and the end of the front app's menus, NookBar takes Hidden's leftmost item, or Visible's when Hidden is empty, at the same distance from that display's right edge. The display has room when that item starts 8 pt right of both the menus' end and the notch's right edge.
  - Without a reading, a display without a notch has room and one with a notch has none.
  - A change of the display in use takes that display's answer at once, before any recovery or waiting collapse in the same check, so that they carry it. The answer from a reading follows.
- **The user's choice wins.** A click or a Settings command that collapses Hidden ends the hold, and stops room checks, until the display in use changes or NookBar launches again.
  - A command that only opens zones, or collapses Always hidden alone, keeps the hold.
  - A return that waits, such as a recovery while the pointer is in the menu bar, takes the hold when it runs. NookBar moves nothing for the room before it.

### Visible kept right of the notch (HIDE-08)

- The setting, Keep items right of the notch (`menuBar.moveFromNotch`, off by default), moves into Hidden the Visible items that leave NookBar's icon no room right of a notch.
- **How NookBar measures.** The icon and every item right of it take their widths and the gaps the reading shows. A gap across the reading's own notch counts as the reading's median gap. The room left at the right edge counts too.
- **The room.** That total must fit between the notch's right edge plus 48 pt and the display's right edge. The 48 pt (`NotchCheck.clearance`) is MenuBarAgent's » of 18 pt with its gap, plus the margin macOS kept beside the notch on 2026-11-20.
- **What moves.** Items with a stable key that are not locked go, from the one next to the icon, until the rest fits. Each is tried once a session, and HIDE-08's holds still apply.

### The secondary bar (BAR-04)

- The bar lays its members out in one row.
- When the row is wider than the display less 8 pt on each side and the bar's padding, the bar takes that width, and the row scrolls sideways, starting at its right end.

## Rejected alternatives

- **Hiding an item on the built-in bar only.** A long item placed among the Visible items would do it, but it leaves a blank gap of 600 pt or more on the LG's bar.
- **A fourth zone whose lengths switch with the display in use.** At a switch with 1080 pt lengths, finding 38 read the order wrong for up to 1.1 s, and macOS once left NookBar's icon among other apps' items.
- **Applying HIDE-09's display records when the display in use changes.** The records hold the user's choices, not the room, and they apply only after a change of the connected displays.
- **A rule from the notch alone.** It is kept only for when there is no reading: a narrow display without a notch may lack room too.
- **Moving only the items left of the notch.** NookBar's icon itself would still sit left of the notch.

## Consequences

- With the LG in use, the Hidden items show there, and only Always hidden hides. While Always hidden is confirmed empty, no long item lies on the LG's bar, so MenuBarAgent draws no « there.
- While the LG is in use, the built-in display's dimmed bar still spills over the notch. The owner accepted this.
- Visible items that do not fit right of the notch move into Hidden once a session. The owner chooses what stays right of the notch by the order of Visible.
- The first click on the built-in display after a launch, before any full reading, still opens the zone in the bar (HIDE-06's fallback).

## Confirmation

- Tests: `ZonesRoomHoldTests`, `RoomCheckTests`, `NotchCheckTests`, `NotchRunTests`, `SecondaryBarLayoutTests`, and `SecondaryBarControllerTests` (R2).
- `make smoke`'s room step.
- The owner's check P1 of SPEC-FURL-2026-11-20-003 on both displays.

## Revisit when

- macOS lets a status item hide on one display's bar only.
- MenuBarAgent's » moves or changes width, which changes the 48 pt clearance.
- The owner wants Hidden hidden on the LG again.
