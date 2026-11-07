---
id: ADR-FURL-2026-11-06-003
status: accepted
date: 2026-11-06
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarCore/**", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-06: 'Value bây giờ, port đi cùng adapter'", SPEC-FURL-2026-11-06-001]
---

# A NookBarCore port arrives with its adapter; values may come first

## Rule

Add a NookBarCore port only in the change that adds its adapter in NookBarPlatform or NookBarStorage, its wiring in NookBarRuntime and its fake in the tests. Values and pure rules may come before their adapters.

## Context

The product spec's slice 1 asked for NookBarCore "values and ports for every area". Most of those ports (scanning, moving items, dividers, permissions, hotkeys, clicks, capture, rule sources, login, spacing, the concealer) would have had no adapter until their own slice, so only fakes would have used them, and their shape would have been a guess. On 2026-11-06 the owner chose values now and each port with its adapter.

## Decision

- Slice 1 added the values and pure rules every area shares (item identity and the save gate, geometry, zones and the planner, commands and the rule model, settings and diagnostics) and only the ports it implements: `SettingsStoring`, `TextCopying`, `DataFolderShowing` and `LogExporting`.
- Each later slice adds the ports it needs together with their NookBarPlatform or NookBarStorage adapters, their wiring in `NookBarRuntime` and their fakes, in the same change.

## Rejected alternatives

- Every port at once: a dozen protocols that only fakes use, likely rewritten when their adapters arrive.

## Consequences

- No port exists without an adapter that runs it, so each is tested against the system it stands for.
- The product spec's slice list says so, and each slice spec names the ports it adds.

## Confirmation

Review: a change that adds a protocol to `Ports.swift` adds its adapter, wiring and fake in the same change.

## Revisit when

Two slices need to work on one port at the same time and agree its shape first.
