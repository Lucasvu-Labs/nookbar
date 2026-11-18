---
id: ADR-FURL-2026-11-18-003
status: accepted
date: 2026-11-18
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Rules.swift", "NookBarKit/Sources/NookBarCore/RuleEngine.swift", "NookBarKit/Sources/NookBarCore/RevealLeases.swift", "NookBarKit/Sources/NookBarCore/Backup.swift", "NookBarKit/Sources/NookBarPlatform/BluetoothDevices.swift", "NookBarKit/Sources/NookBarPlatform/WiFiNetwork.swift", "NookBarKit/Sources/NookBarPlatform/RuleEnvironmentSources.swift", "NookBarKit/Sources/NookBarUI/RulesController.swift", "NookBarKit/Sources/NookBarUI/SecondaryBarController.swift", "NookBarKit/Sources/NookBarUI/QuickSearchPanel.swift", "NookBarKit/Sources/NookBarUI/AdvancedPane.swift", "NookBar/NookBarRuntime.swift"]
supersedes: []
superseded-by:
refs: ["owner option-card approval 2026-11-18: Recommended A1-A2 (menu-bar-utility Parity Slice 3/3)", SPEC-FURL-2026-11-18-003, ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-07-001, ADR-FURL-2026-11-09-002, HIDE-06, RULE-01, RULE-09, RULE-11, PERM-01, SETT-04]
---

# Drive stateful rule auto-revert, crowded-bar overflow, and HMAC-stripped full configuration backups without polling or synthetic drags

## Rule

Track `revertsWhenEnded` holds per rule in `RuleEngine.step`/`RevealLeases`, route crowded-bar rule reveals to `SecondaryBarController` without `EventDragger`, and strip all HMAC script approvals and machine TCC state on `NookBarBackup` export and import.

## Context

Completing Third-party menu bar managers parity (`SPEC-FURL-2026-11-18-003`) required stateful "while condition holds -> auto-revert" rules (`revertsWhenEnded`), five additional triggers (`wifiDisconnected`, `wifiNotMatching`, `bluetoothDisconnected`, `displayConnected`, `systemAppearance`), crowded-bar rule overflow to `Secondary Bar` (`HIDE-06`), `QuickSearchPanel` Liquid Glass (`NSGlassEffectView`), profile duplication, and single-file full configuration backup/restore (`NookBarBackup`). Naive designs risk polling idle environment state, dropping shared leases (`RULE-09`), overwriting machine `PermissionHistory` (`PERM-01`), or carrying command approvals across files (`ADR-FURL-2026-10-22-005`).

## Decision

- **Pure stateful `RuleEngine.step` and per-rule `RevealLeases`**:
  - Extend `RuleEngine.step(_:at:calendar:)` to return `Transition(fired:ended:)` with one-shot `nextWindowBoundary` and `nextWifiDeadline` (`roamingGrace = 10 s`) timers, `DisplayWatching`/`AppearanceWatching` notification adapters started only when enabled rules need them (`RULE-01`), and cached Bluetooth names from `start()`/`connected` for `bluetoothDisconnected`.
  - Track holds per `rule.id` in `RevealLeases` (`.distantFuture` omitted from `nextEnd`), releasing a zone or reverting `returnProfileID` (`.revertedProfile`) only when no remaining rule or timed lease holds it (`RULE-09`), and restrict `testRule` to `rule.action` with a finite duration (`seconds ?? 10 s`).
- **Crowded-bar overflow via `SecondaryBarController`**:
  - Route rule and `nookbar://show` reveals through `SecondaryBarController.openForRuleOverflow` / `closeRuleOverflow` (`CloseReason.ruleEnded`) when `alwaysShow` is on or `RoomCheck.fits` returns `false`, posting zero synthetic events (`ADR-FURL-2026-11-09-002`) and leaving user-opened group views untouched.
- **Sanitized `NookBarBackup` and live-controller restore**:
  - Export and decode `nookbar-backup` (`version = 1`, `<= 2 MB`) stripping `approval` (`holding(nil)`), `keptAsWritten`, `unplaced`, and machine state (`welcome`, `permissions`, `layoutUnsettled`, `ProfileState`) in both directions, while `BackupModel.importBackup` preserves the target Mac's `PermissionHistory`, `WelcomeState`, `layoutUnsettled`, and `ProfileState` and reloads live controllers atomically.

## Rejected alternatives

- Copying the raw `Application Support` folder for backups: leaks `session.lock`, overwrites target-Mac `PermissionHistory` (`PERM-01`), and skips schema/limit checks.
- Timer polling for display or appearance rules: wastes idle CPU and violates `RULE-01`.

## Consequences

- Stateful rules, 5 new triggers, crowded-bar overflow, Rule Editor helpers, Liquid Glass Quick Search, Profile `Duplicate`, and full backups work end-to-end under NookBar's public-API and safety boundaries.

## Confirmation

`RuleModelTests`, `RuleEngineTests`, `RuleEditTests`, `RuleLogTests`, `RevealLeasesTests`, `ProfileRulesTests`, `BackupTests`, `RulesControllerTests`, `RulesPaneTests`, `SecondaryBarControllerTests`, `QuickSearchPanelTests`, `ShortcutsPaneTests`, `ProfilesControllerTests`, `BackupModelTests`, `UIBoundaryTests`, `agk run decision-log check --strict`, and full V3 gates.

## Revisit when

`NookBarBackup` adds a second schema version or macOS introduces new status-bar automation primitives.
