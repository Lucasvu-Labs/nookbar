---
id: ADR-FURL-2026-11-09-002
status: accepted
date: 2026-11-09
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/RuleEngine.swift", "NookBarKit/Sources/NookBarCore/RevealLeases.swift", "NookBarKit/Sources/NookBarUI/RulesController.swift", "NookBarKit/Sources/NookBarUI/ZonesController.swift", "NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift", "NookBarKit/Sources/NookBarPlatform/WiFiNetwork.swift", "NookBarKit/Sources/NookBarPlatform/BluetoothDevices.swift", "NookBarKit/Sources/NookBarPlatform/PowerSources.swift", "NookBarKit/Sources/NookBarPlatform/ClockChanges.swift", "NookBarKit/Sources/NookBarPlatform/CommandApprovals.swift", "NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift", "NookBar/NookBar.entitlements", "NookBar.xcodeproj/project.pbxproj", "NookBar/InfoPlist.xcstrings", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-09-013, ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-07-001, ADR-FURL-2026-11-09-001, RULE-01, RULE-04, RULE-05, RULE-09, PERM-02, PERM-05, "owner's decision of 2026-11-07 in the product spec, section 8: 'Each permission joins with its first feature: Location and Bluetooth with slice 9'", "owner's standing word of 2026-11-08: 'e cứ triển khai hết toàn bộ slice để app chạy được ko cần hỏi', no option cards (Q1, Q9, Q11 of SPEC-FURL-2026-11-09-013)", "owner option card 2026-11-10: 'Chấp nhận cả ba' for ADR-FURL-2026-11-09-002, ADR-FURL-2026-11-10-001 and ADR-FURL-2026-11-10-002"]
---

# Rules watch only what an enabled rule needs, show zones through holds, and ask for Location and Bluetooth with their entitlement and usage strings

## Rule

Start a rule's source only while an enabled rule needs it, Wi-Fi and Bluetooth only once their permission is granted. Show a rule's zone or item through a zones hold, never a drag. Ask for Location and Bluetooth only on Allow… or Grant…, with the Location entitlement and three usage strings.

## Context

Slice 9 makes the rule model of slice 1 run: app, power, Wi-Fi, Bluetooth, time-window and shell-command triggers, actions that show a zone, an item or a profile, and Location and Bluetooth in Settings › Permissions. The draft polled its script, icon and time-window checks and moved an item into Visible to show it, which needed Accessibility, posted events and touched the saved layout. CoreWLAN gives a Wi-Fi name only to an app that may use Location, a Release build with the Hardened Runtime needs `com.apple.security.personal-information.location` for that (finding 7 of the product spec), macOS shows a Location or Bluetooth prompt only with a usage description in Info.plist, and `.agents/review/security.md` asks for the owner's word and a record for a new entitlement or usage description. The owner decided on 2026-11-07 that Location and Bluetooth join with slice 9 (ADR-FURL-2026-11-07-001).

## Decision

- Sources: the apps' key-value observing and the activation notification (`RunningApps`), the power source notification (`PowerSources`), CoreWLAN's network and link events (`WiFiNetwork`), IOBluetooth's connect and disconnect notifications (`BluetoothDevices`) and the wake, clock, time zone and day notifications (`ClockChanges`), each registered only between `start` and `stop`, each in its own adapter. `RulesController` starts one only while an enabled rule needs it; Wi-Fi only while Location is granted and Bluetooth only while Bluetooth is allowed, so no CoreWLAN or IOBluetooth call can run, or prompt, without the grant. Time windows use one one-shot timer to the next start; a shell check is a one-shot timer re-armed after each check. Nothing polls. Each source starts with a baseline that fires nothing.
- Actions: Show zone and Show item hold the zone the last full reading placed the item in, through `ZonesController.beginRuleLease`, kept apart from a delegated click's lease; a hold ends at its time, on the user's collapse, when a full reading does not find its item, or as NookBar quits. Switch profile is a request from the source `rule`, a run of `LayoutController` whose drags only `EventDragger` posts (ADR-FURL-2026-11-08-003).
- Permissions: `SystemPermissions` reads `CLLocationManager.authorizationStatus` and `CBManager.authorization`, makes its location manager only when Location is first read (only while a rule needs it or Settings is open), asks with `requestWhenInUseAuthorization` and by making a `CBCentralManager`, only on Allow… or Grant…, and passes on each change macOS reports. The app is signed with `com.apple.security.personal-information.location` and its Info.plist holds `NSLocationUsageDescription`, `NSLocationWhenInUseUsageDescription` and `NSBluetoothAlwaysUsageDescription`, with Vietnamese in `InfoPlist.xcstrings`; `make sign-check CONFIG=Release` checks all four.
- System frameworks: CoreWLAN, IOBluetooth, IOKit's power sources, CoreLocation, CoreBluetooth, Security (the keychain of ADR-FURL-2026-10-22-005) and CryptoKit (its HMAC), each only in the adapter `RuleBoundaryTests` names; NookBarUI imports none of them (`UIBoundaryTests`). No third-party code.

## Rejected alternatives

- Move the item into Visible for a lease, as the draft did: it needs Accessibility and posted events for every rule and changes the saved layout; a hold of its zone shows the item without either.
- Poll the battery, the Wi-Fi name or the time: PERF-02 and RULE-01 want no repeating timer for them.
- Start the Wi-Fi and Bluetooth sources whatever the permission: an IOBluetooth call may raise the Bluetooth prompt by itself, and a missing Wi-Fi name would read as leaving the network.
- Leave Location out of the Release build: the Wi-Fi rules would never fire there.

## Consequences

- An item's rule shows its whole zone, other items of that zone with it.
- A Wi-Fi or Bluetooth rule waits, and says so, until its permission is granted; its source then starts without a relaunch.
- The Release build carries one more entitlement, and macOS shows NookBar's own words when it asks.
- The rules' real Location, Bluetooth, Wi-Fi, keychain and shell runs are checked only with the owner watching; the tests run on fakes.

## Confirmation

`RuleEngineTests`, `RevealLeasesTests`, `RulesControllerTests` (sources started only with their rule and permission, holds and their ends), `ZonesControllerTests` (a rule's hold is not `isLeased`), `SystemPermissionsTests`, `PermissionsModelTests`, `PermissionBoundaryTests` and `RuleBoundaryTests`, smoke step 18, and `make sign-check CONFIG=Release` for the entitlement and the usage descriptions.

## Revisit when

The owner wants an item moved into Visible by itself for a rule, a rule needs another permission, or NookBar gets a Developer ID team and a provisioning profile (the data protection keychain of ADR-FURL-2026-10-22-005).
