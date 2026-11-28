---
id: ADR-FURL-2026-11-26-007
status: accepted
date: 2026-11-26
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/StyleEvents.swift", "NookBarKit/Sources/NookBarUI/StyleController.swift", "NookBarKit/Sources/NookBarUI/StyleOverlay.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarPanel.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/StatusItemController.swift", "NookBar/HotkeyBench.swift", "NookBar/NookBarRuntime.swift"]
supersedes: []
superseded-by:
refs: ["owner option card A2 2026-11-26: Làm mượt lớp bề mặt 120Hz, giữ vách ngăn vật lý 1 bước", "owner option cards 2026-11-28 (SPEC-FURL-2026-11-28-001)", SPEC-NOOKBAR-2026-11-26-002, SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-10-001, ADR-FURL-2026-11-25-002, ADR-FURL-2026-11-26-002, ADR-FURL-2026-11-26-003, HIDE-27, HIDE-28, BAR-12, SEARCH-08, STYLE-07, STYLE-09]
---

# Move NookBar's own surfaces at the display's refresh rate when zones hide or show, while the dividers keep changing in one step

## Rule

When Reduce Motion is off, move NookBar's own surfaces at the display's refresh rate: morph Split Bar or Pills capsules when a zone hides or shows with the count unchanged (0.20 s), cross-fade Pills that change count (0.18 s), fade panels race-safely, and pulse the icon when Hidden changes.

## Context

Under ADR-FURL-2026-11-25-002 the lengths of NookBar's dividers change in one step on clicks, hover, scroll and shortcuts, because animating 1 pt to 1200/700 pt slides hidden icons across the middle of the bar (G10, finding 27). NookBar's own surfaces, the style overlay's capsules, the secondary bar, Quick Search and the icon, changed in one frame too. On 2026-11-26 the owner asked for them to move smoothly (card A2).

agy's first version animated every reading of the bar's items, so switching apps ran a display link on a style that had not changed; documented a Full Bar morph that never ran, since a zone change does not alter Full Bar; faded the panels' layers rather than their windows, so a reopened panel could stay half drawn or be closed by a stale fade; and documented "120 Hz" on every display and a 0.16 s spring that settles in about 0.4 s. The review of 2026-11-28 (SPEC-FURL-2026-11-28-001) found these.

## Decision

- **The style overlay (`StyleController`, `StyleOverlayPanel`).** Only a style edit or a zone that hides or shows (`StyleCause.zones`) animates, never a plain reading of the items (`StyleCause.items`) or a change of app. With the same style, bar height, appearance and notch and the same number of capsules, the capsules morph in place over 0.20 s (ease-out) on the display's own `DisplayLinkTicker`, in one view; Pills that change count cross-fade over 0.18 s, a style edit over 0.25 s; Split Bar that changes count draws at once. A change during a morph goes on from where the capsules are.
- **The secondary bar (`SecondaryBarPanel`).** It opens by sliding 16 pt down and fading the window in over 0.24 s (BAR-12), resizes over 0.18 s while open, and closes by fading the window out over 0.15 s while it glides 8 pt up, ignoring the mouse from the start. Opening it again during that fade goes on from the alpha and frame it has; the fade's end only finishes the transition it belongs to (`transitionGeneration`), so it never closes a bar opened again.
- **Quick Search (`QuickSearchPanel`).** It opens by fading the window in over 0.16 s while its content springs from 97 % about its middle (stiffness 360, damping 26, mass 0.8, settling in about 0.4 s), with the window's frame unchanged; it closes by fading the window out over 0.12 s, clearing the query at once, without resigning key or taking clicks while it fades. SEARCH-08's bench waits 200 ms after a close, past the fade.
- **The icon (`StatusItemController`).** When Hidden opens or closes, and only then, the chevron turns half a turn (stiffness 250, damping 18, mass 0.8) with a scale bounce from 0.90, and the other icon styles pulse from 0.84 about their middle (stiffness 340, damping 20, mass 0.7). Always Hidden alone, or a rule that keeps a zone, does not move the icon.
- **Reduce Motion and the dividers.** With Reduce Motion on every surface changes at once, and the dividers' lengths keep changing in one step.

## Rejected alternatives

- Animating the dividers' lengths again: slides hidden icons across the bar (G10) and delays the press shields and SEARCH-08.
- Cross-fading two looks while Split Bar's capsules change width: two borders and two glass backdrops show mid-fade.
- Animating every reading of the items (agy's first version): a display link runs on every app switch with an unchanged style, against STYLE-07.
- Fading the panels' layers: the window's shadow stays, and a stale end can hide a panel opened again.
- Moving Quick Search's frame while it opens: its frame is the one the tests and SEARCH-08 rely on.

## Consequences

- Hiding and showing Hidden glides Split Bar and Pills capsules, the secondary bar and the icon at the display's refresh rate (60 Hz or 120 Hz); Full Bar and plain item readings draw without motion.
- STYLE-07's frame budget is measured by `make measure` for a style's fade only; the zone morph, the Pills cross-fade, the pills' read-again and the icon's pulse are not measured yet (r2-c1-app-perf-budgets-scripts-1).
- With Reduce Motion, and in `make snapshots`, every surface is drawn settled.

## Confirmation

`StyleTransitionTests` (morph in place, a change mid-morph going on from the capsules' place, Reduce Motion stopping the ticker), `StyleControllerTests` R12.a to R12.c, `SecondaryBarPanelTests` and `QuickSearchPanelTests` (opening during a fade, a stale fade end, Reduce Motion), `StatusItemControllerTests` R5, `UIBoundaryTests`, `make smoke`, `make snapshots`.

## Revisit when

macOS lets status items clip their content while their length animates, or `make measure` gains a bench for the zone motion.
