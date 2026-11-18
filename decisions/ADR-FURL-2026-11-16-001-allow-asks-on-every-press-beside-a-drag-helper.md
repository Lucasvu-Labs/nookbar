---
id: ADR-FURL-2026-11-16-001
status: accepted
date: 2026-11-16
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift", "NookBarKit/Sources/NookBarPlatform/SystemSettingsPanes.swift", "NookBarKit/Sources/NookBarCore/Permissions.swift", "NookBarKit/Sources/NookBarCore/PermissionHelper.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarUI/PermissionsModel.swift", "NookBarKit/Sources/NookBarUI/PermissionHelperController.swift", "NookBarKit/Sources/NookBarUI/PermissionHelperPanel.swift", "docs/specs/nookbar-v1.md"]
supersedes: [ADR-FURL-2026-11-07-001]
superseded-by:
refs: ["owner option card 2026-11-16: 'Hỏi lại + bảng kéo icon' (SPEC-FURL-2026-11-16-001)", "owner option card 2026-11-16: 'Thêm nút Restart NookBar'", "owner option card 2026-11-07: 'Duyệt, bắt đầu' (SPEC-FURL-2026-11-07-001)", "owner option card 2026-11-07: Location and Bluetooth 'Để slice 9'", SPEC-FURL-2026-11-16-001, SPEC-FURL-2026-11-07-001, PERM-01, PERM-02, PERM-08, PERM-11, PERM-12]
---

# Allow… asks macOS on every press, beside a helper to drag NookBar into the list

## Rule

Read permissions only with checks that never prompt; ask macOS only in SystemPermissions, only on Allow…. For Accessibility and Screen Recording, ask on every press while not allowed and open System Settings at the pane, with NookBar's drag helper beside it. Keep asked and seen-granted.

## Context

ADR-FURL-2026-11-07-001 asked macOS on the first Allow… only, and opened System Settings on every later press, since macOS does not ask again. On 2026-11-16, after Debug builds moved to the Apple Development identity (ADR-FURL-2026-11-13-002), the owner pressed Allow… and could not find NookBar in System Settings › Privacy & Security › Device Control and Data Access. The logs of tccd, universalAccessAuthWarn, System Settings and NookBar showed why (SPEC-FURL-2026-11-16-001):

- TCC keeps one row per permission and bundle ID, with the code requirement of the build it was granted to. The rows of the old self-signed build still showed NookBar switched on, but the new signature did not match them, so NookBar was not allowed.
- universalAccessAuthWarn, which shows the Accessibility alert, adds an app to the list only when its bundle ID is missing from it, so the press changed nothing.
- Once those rows were removed (in System Settings, then with `tccutil reset All`), nothing could list NookBar again: every later Allow… only opened System Settings, and the owner had to find NookBar.app by hand, in a hidden folder among about 60 copies that Launch Services knows.

Asking macOS again lists a missing app again: for Accessibility, universalAccessAuthWarn adds it switched off and shows its alert; for Screen Recording, macOS asks and adds a row whenever none exists. Dragging an app bundle into a list records the requirement of the bundle dragged.

## Decision

- `PermissionChecking.isGranted` reads with `AXIsProcessTrusted` and `CGPreflightScreenCaptureAccess`, and Location and Bluetooth with `CLLocationManager.authorizationStatus` and `CBManager.authorization`, which never prompt. `PermissionRequesting.request` is the only call that asks macOS, and `SystemPermissions` in NookBarPlatform is the only file of the shipped code that holds the calls that prompt.
- Accessibility and Screen Recording: every press of Allow… while the permission is not allowed asks macOS, records the ask, opens System Settings at the permission's pane and asks for NookBar's helper. Open System Settings asks for the helper too, and never asks macOS.
- The helper is a small non-activating panel beside System Settings' window, shown only while System Settings is the frontmost app. It holds the running copy's icon to drag into the list, says to turn NookBar on, and, for a row that shows NookBar on while it is not allowed, says to turn it off and on again or to remove it with − and drag it in again. It reads System Settings only from the running apps and the window list's owners, levels and bounds, never a window's name or picture, so it needs no Screen Recording. It closes once NookBar's own check allows the permission, when the user closes it, when another permission's helper replaces it, when System Settings quits or has not started 5 s after the request, or after 10 minutes with System Settings behind other apps. It never shows when only NookBarScanner is not trusted.
- Screen Recording applies only to a NookBar that starts after the grant: once NookBar opened its pane in this run and it is still not allowed, its rows and its helper offer Restart NookBar, which restarts through `AppRestarter` with the launch arguments a Debug build passes on.
- Location and Bluetooth: Allow… asks while macOS answers not determined and opens System Settings otherwise, with no helper. Automation follows PERM-07 (ADR-FURL-2026-11-10-004).
- `settings.json` keeps, per permission, whether NookBar asked and whether a check ever saw it granted, which gives `notDetermined`, `denied` and `revoked`. Reset All Settings keeps them.
- Each permission joins with the first feature that needs it.

## Rejected alternatives

- Asking once and only opening System Settings afterwards (ADR-FURL-2026-11-07-001): once the user or `tccutil` removes NookBar's row, nothing lists NookBar again, and the user has to find the app.
- Reading TCC.db to find a stale or missing row: it needs Full Disk Access, and the kit guard denies it.
- Resetting NookBar's rows itself with `tccutil`: it changes privacy settings behind the user's back.
- A helper that finds System Settings' list through Accessibility: it needs the permission it is there to get.
- A helper that always floats: it covers other apps while System Settings waits behind them.
- A helper the user can drag elsewhere: a chosen position fights the helper's place beside System Settings' window.
- A third-party package for the helper: no new dependency without the owner's word, and the helper is small.
- One port that reads and asks: the reading path would hold the call that prompts.

## Consequences

- While NookBar is not trusted, each press of Allow… for Accessibility can show macOS's alert again.
- While a helper is asked for, NookBar reads the permissions every second and looks at System Settings twice a second, for at most 10 minutes after System Settings was last in front; an idle NookBar does neither.
- A later feature that needs a permission asks inline through `PermissionsModel.allow`, never at launch or by repeating the welcome window (ONB-03).
- S0's probes in `NookBar/Probes/` stay apart: Debug only, and they ask only through the owner's `make probe-grants`.

## Confirmation

`PermissionBoundaryTests` fails when a file other than `SystemPermissions.swift` in the shipped code holds a prompting call; `PermissionsModelTests` checks that every press asks and opens System Settings, when the helper is asked for and closes, and when Restart NookBar shows; `PermissionHelperControllerTests` and `PermissionHelperPlacementTests` check where the helper shows and when it closes; `SystemSettingsWindowTests` checks that the adapter reads no window name; `make smoke` fails when any copy logs a request.

## Revisit when

macOS offers a way to list an app in a privacy pane or to read whether it is listed, stops showing the Accessibility alert on repeated requests, or stops taking apps dropped into its lists; or a permission needs to be asked for outside a press of Allow…, such as from an automation command.
