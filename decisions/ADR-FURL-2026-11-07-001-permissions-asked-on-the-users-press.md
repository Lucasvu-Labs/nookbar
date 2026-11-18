---
id: ADR-FURL-2026-11-07-001
status: superseded
date: 2026-11-07
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift", "NookBarKit/Sources/NookBarCore/Permissions.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarUI/PermissionsModel.swift", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by: ADR-FURL-2026-11-16-001
refs: ["owner option card 2026-11-07: 'Duyệt, bắt đầu' (SPEC-FURL-2026-11-07-001)", "owner option card 2026-11-07: Location and Bluetooth 'Để slice 9'", SPEC-FURL-2026-11-07-001, PERM-01, PERM-02, PERM-08]
---

# Permissions are asked for on the user's press, through one adapter

## Rule

Read Accessibility and Screen Recording only with checks that never prompt. Ask macOS only in SystemPermissions, only when the user presses Allow…; once asked or revoked, open System Settings instead. Keep asked and seen-granted in settings.json; add each permission with its first feature.

## Context

The product spec asks for permissions only when the user turns on the feature that needs them, after saying why (rule 5, PERM-01, PERM-02). Slice 2 (SPEC-FURL-2026-11-07-001) built the first permission code: the welcome window's permissions step and Settings › Permissions. macOS gives no non-prompting way to tell "never asked" from "denied" for Accessibility and Screen Recording, shows the Screen Recording prompt only once, and applies that permission only from the next launch. S0's Debug-only probes already ask for both permissions, for the owner's `make probe-grants`.

## Decision

- `PermissionChecking.isGranted` reads with `AXIsProcessTrusted` and `CGPreflightScreenCaptureAccess`, which never prompt. `PermissionRequesting.request` is the only call that asks macOS, and `SystemPermissions` in NookBarPlatform is the only file of the shipped code that holds `AXIsProcessTrustedWithOptions` with the prompt option and `CGRequestScreenCaptureAccess`.
- NookBar calls `request` only from an Allow… press, the first time for each permission. Once NookBar asked, or the permission is revoked (granted once, off now), Allow… opens System Settings at the permission's Privacy & Security pane, since macOS does not ask again.
- `settings.json` keeps, per permission, whether NookBar asked and whether a check ever saw it granted, which gives `notDetermined`, `denied` and `revoked`. Reset All Settings keeps them.
- Each permission joins with the first feature that needs it: Accessibility and Screen Recording in slice 2, Location and Bluetooth with the Wi-Fi and Bluetooth rules of slice 9, with their usage descriptions and entitlements then.

## Rejected alternatives

- One port that reads and asks: the reading path would hold the call that prompts.
- Reading TCC.db to tell "never asked" from "denied": it needs Full Disk Access, and the kit guard denies it.
- Asking again on every Allow…: macOS shows the Screen Recording prompt only once, so later presses would do nothing.
- All four permissions in slice 2: Location and Bluetooth would only ever read "Not needed" until slice 9, at the price of two frameworks and usage descriptions now.

## Consequences

- A later feature that needs a permission asks inline, through `PermissionsModel.allow`, never at launch or by repeating the welcome window (ONB-03).
- S0's probes in `NookBar/Probes/` stay apart: Debug only, and they ask only through the owner's `make probe-grants`.

## Confirmation

`PermissionBoundaryTests` fails when a file other than `SystemPermissions.swift` in the shipped code holds a prompting call; `SystemPermissionsTests` checks that 100 reads ask nothing; `PermissionsModelTests` checks the first and later Allow…; `make smoke` fails when any copy logs a request.

## Revisit when

macOS offers a non-prompting check that tells "never asked" from "denied", or a permission needs to be asked for outside a press of Allow…, such as from an automation command.
