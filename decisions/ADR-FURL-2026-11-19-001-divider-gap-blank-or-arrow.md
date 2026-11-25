---
id: ADR-FURL-2026-11-19-001
status: superseded
date: 2026-11-19
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ZoneLayout.swift", "NookBarKit/Sources/NookBarCore/NookBarSettings.swift", "NookBarKit/Sources/NookBarCore/MenuBarGeometry.swift", "NookBarKit/Sources/NookBarCore/Diagnostics.swift", "NookBarKit/Sources/NookBarUI/StatusItemHosting.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarUI/PointerRevealController.swift", "NookBarKit/Sources/NookBarUI/OwnItemsController.swift", "NookBarKit/Sources/NookBarUI/MenuBarPane.swift", "NookBar/NookBarRuntime.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-24-004
refs: ["owner option cards 2026-11-19: Đủ 3 kiểu (Recommended), Cả hai vùng (Recommended), then after the design workflow Để trống + Mũi tên (Recommended) and Giữ, chỉnh sau khi xem (Recommended)", SPEC-FURL-2026-11-19-002, ADR-FURL-2026-11-17-007, HIDE-03, HIDE-10, HIDE-23, HIDE-31, HIDE-32]
---

# The gap beside a shown zone's divider is Blank or an Arrow, and no extension is ever turned off

## Rule

Draw the gap beside a shown zone's divider as the user picks: Blank (extension at 0 pt) or Arrow (extension at 9 pt with a ‹ that collapses its zone on a plain left click). Never turn an extension off for it; a Hide while shown style needs its own record after a probe.

## Context

While a zone shows, its extension stays on at 0 pt, and macOS keeps 16 pt of margins around every status item (finding 18: an item's window is its length plus 16 pt). On 2026-11-19 the owner saw that slot between the hidden divider's line and the next icon as a missing icon. He asked for a setting of his own, picked three styles for both zones (Blank, Arrow, Hide while shown), and approved a design workflow. Three designers and a judge, about 855,000 tokens in all, found Hide while shown not worth its risk for 16 pt:
- every collapse would rely on where macOS puts an item back after `isVisible` goes false and true, which finding 19 showed to be unreliable;
- collapse shortcuts would take 300 to 600 ms, against SEARCH-08's 40 ms;
- NookBar would write its real defaults, which no automated run may exercise;
- a crash-recovery path would be needed;
- with lines off, the divider's own 17 pt slot stays anyway.

The owner then chose Blank and Arrow now, and the arrow kept beside a chevron icon, to be tuned after the snapshots.

## Decision

- **The setting:** `MenuBarSettings.dividerGap` is `blank` (the default) or `arrow`, saved as `menuBar.dividerGap`. A missing key or an unknown value reads `blank`. It applies to both zones and shows in Settings › Menu Bar › Customize as "Gap beside the divider". Diagnostics' "Hiding:" line names it.
- **The layout:** `ZoneLayout.states(..., gap:)` gives a shown zone's extension `DividerLength.arrow` (9 pt) and `ControlState.Line.arrow` with the Arrow gap, and 0 pt with no mark with Blank. A collapsed pair and an Always hidden zone confirmed empty never get the arrow. The arrow travels the dividers' line path (`apply` and `drawLines`), so `apply` takes it off before a pair grows.
- **The press:** `StatusBarItem` arms its button only while it draws the arrow, through `StatusItemClickTarget`, which it shares with NookBar's spacers, groups and widgets and which drops a click NookBar posted (HIDE-29).
  - `pressCounts(modifiers:)` passes only a plain left press.
  - The press collapses the zone through `ZonesController.change(cause: .click)`: Hidden's arrow hides Hidden and Always hidden, Always hidden's arrow hides Always hidden only.
  - Its label and help are "Hide Hidden Items" and "Hide Always Hidden Items".
- **The pointer:** after an arrow's collapse, `PointerRevealController.spendGesture()` spends hover and click in the stretch under the pointer until the pointer leaves it or comes to another display. Scrolling still counts.
- **What does not change:**
  - Every item stays on (`StatusItemHosting.isVisible` stays read-only).
  - The icon hides by its length (HIDE-11).
  - Every rule of ADR-FURL-2026-11-17-007 holds as it is.

## Rejected alternatives

- Hide while shown now, turning the extension off while its zone shows: the risks listed in Context. It comes back only with its own record, after a feasibility probe on the real bar shows no misplacement in 50 cycles.
- Shrinking the margins: no public API gives one status item narrower margins, and the system spacing (BAR-08, BAR-09) changes every app's items.
- An SF Symbol arrow: its size and weight follow the menu bar's font and differ from the dividers' drawn lines.
- Routing the arrow's press through the pointer reveal: the shown zone's stretch there has no action, and a status button's own action keeps VoiceOver's press working.
- Per-zone styles: one choice for both zones keeps Settings simple, and the owner asked for both.

## Consequences

- HIDE-32's "an extension is always on, 0 pt while its zone shows" gains the Arrow style's 9 pt; HIDE-10 gains the arrow as a second kind of mark.
- With the Arrow gap, each shown zone takes 9 pt more, which the existing no-room and notch notices cover.
- The arrow's look is tuned after the owner sees `divider-gap-arrow` and `divider-gap-arrow-dark` from `make snapshots`.

## Confirmation

- Tests:
  - `NookBarSettingsTests` (R1.a to R1.c);
  - `DiagnosticsReportTests` (R1.d);
  - `ZoneLayoutTests` (R2.a to R2.c, R5.b);
  - `ZonesControllerTests` (R3.a to R3.d, R5.a, INV1, INV2);
  - `PointerRevealControllerTests` (R4.a to R4.c).
- The snapshots `divider-gap-arrow`, `divider-gap-arrow-dark` and `settings-menu-bar-gap-arrow`.
- The V3 chain, `agk run decision-log check --strict`, and the independent review.
- The owner's press on the real arrow after install.

## Revisit when

The owner wants the gap gone entirely after living with the arrow, so a Hide while shown style is reopened through a probe and a new record, or macOS offers a public way to give one status item narrower margins.
