---
id: ADR-FURL-2026-11-06-002
status: accepted
date: 2026-11-06
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarStorage/**", "NookBar/NookBarRuntime.swift", "scripts/smoke.sh", "scripts/measure.sh", "Makefile"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-06: 'Bản đo riêng, thư mục thử'", SPEC-FURL-2026-11-06-001, "docs/specs/nookbar-v1.md DATA-01 to DATA-07, PERF-09"]
---

# NookBar keeps versioned data files in the folder it is given, and only Debug and measure builds take another folder

## Rule

Keep each kind of data as one JSON file with an integer schemaVersion in the folder NookBarStorage is given; write whole, 0600 in a 0700 folder; set aside unreadable or newer files. Only Debug and measure builds read -NookBarDataFolder.

## Context

The draft wrote its data with default modes and no version, and left `settings.json` and `profiles.json` in the owner's data folder (finding 8). DATA-07 forbids tests and scripts to touch the real folder, but `make smoke` runs the Debug build and `make measure` (PERF-09) a Release build, and Foundation takes the home folder from the user database, not from `HOME`. On 2026-11-06 the owner chose a separate measure build with a test folder over measuring the shipped build on the real folder.

## Decision

- NookBarStorage, a module that depends on NookBarCore only, keeps `settings.json`, `profiles.json`, `rules.json`, `layout.json` and `rule-log.json`, each a JSON object with an integer `schemaVersion` at the top. Its store takes the folder as an argument with no default.
- A save writes a temporary file with mode 0600 in the folder, flushes it and renames it over the file, one save at a time; the folder has mode 0700, and looser modes of the folder and its files are repaired at launch. Settings are saved 300 ms after the last change, never on a timer, never when nothing changed, and at once when NookBar quits.
- A file that does not decode, or holds a newer `schemaVersion`, is renamed to `<name>.unreadable-<yyyyMMdd-HHmmss>.json` (`-2`, `-3` when taken), never overwritten, and the 5 newest per name are kept; NookBar starts with defaults and Settings › About names the copy once. A JSON file without `schemaVersion` moves once, unread, into `Draft-2026-11/`. When a file cannot be moved aside, its kind is not saved that session.
- `session.lock` holds the process ID and start time while NookBar runs: written after the single-copy check, removed on quit and SIGTERM, and judged at the next launch. Absent means clean, a live copy's lock is left alone, and anything else, the draft's plain text included, is an abnormal end that is logged and replaced.
- The data folder is `~/Library/Application Support/<bundle ID>`. Builds compiled with `DEBUG` or `NOOKBAR_MEASURE` take `-NookBarDataFolder <path>` instead, and a Debug restart passes it on. `make smoke` gives every copy a temporary folder, and `make measure` builds the Release configuration with `NOOKBAR_MEASURE` into `build/measure` and checks the hook is there before it runs anything.

## Rejected alternatives

- Measuring the shipped Release build: it would write `session.lock` in the owner's real folder and move the draft's files there.
- Pointing `HOME` elsewhere: Foundation ignores it for the Application Support folder.
- Migrating the draft's files: they have no version to migrate from, and their rules carry approvals NookBar must not trust.
- `Data.write(options: .atomic)`: its temporary file takes the default mode, readable by others until it is renamed.

## Consequences

- The first launch of a slice-1 build on the owner's Mac moves the draft's two files into `Draft-2026-11/` and tightens the folder's modes.
- `make measure` builds the app a second time, for this Mac's chip only; the shipped Release build has no `NookBarDataFolder` string, which a `strings -a` check shows.
- A later slice adds its settings with defaults, so a `settings.json` of version 1 still reads.

## Confirmation

`DataStoreTests`, `SettingsFileTests` and `SessionMarkerTests` in `NookBarStorageTests`; `make smoke` (temporary folder, kill -9, second copy, restart, real folder unchanged); `make measure` (its hook check, real folder unchanged); `strings -a` over the Release bundle.

## Revisit when

NookBar ships through a channel that needs another data location, a format change needs a migration, or Apple offers a supported way to redirect a Release build's data in tests.
