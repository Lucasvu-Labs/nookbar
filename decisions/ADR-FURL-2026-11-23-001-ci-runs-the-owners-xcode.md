---
id: ADR-FURL-2026-11-23-001
status: accepted
date: 2026-11-23
decision-makers: [owner]
scope: [".github/workflows/**", ".xcode-version", "Makefile"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-23: 'CI dùng Xcode 27.1 (Recommended)'", "owner option card 2026-11-23: 'Bỏ smoke, snapshots (Recommended)'", SPEC-FURL-2026-11-23-001, ADR-FURL-2026-11-13-002, ADR-WS-2026-10-17-007]
---

# CI builds with the Xcode the owner builds with

## Rule

CI runs on GitHub's `xcode-27` runner with the Xcode that `.xcode-version` names, the one this Mac builds and ships with, never the newest on a runner. `make lint` and `make test` stop first when the Xcode here is another version.

## Context

CI first ran on NookBar's code on 2026-11-23, when the repository was first pushed. The workflow had been there since the skeleton (0aced11, 2026-11-03), but nothing ran it until pull request #1. All seven runs failed, each at a different step (runs 45117206741 to 45126497474). The job ran on GitHub's `macos-26` runner and took the newest Xcode 26 or 27 there, 26.6, while every change since 2026-11-03 had been checked with Xcode 27.1 on the owner's Mac.

Five of the failures came from that difference:
- Xcode 26.6's swift-format flagged force unwraps in Swift Testing files.
- Swift 6.3 gave up type-checking an array literal, and inferred isolation differently.
- The macOS 26.5 SDK lacks `NSGlassEffectView.effectIsInteractive`.
- Xcode 26.6 names a package target's build folder `NookBarUI.build` where Xcode 27 writes `NookBarUI-t.build`, which `make strings-in-sync` reads.

One failure came from the runner ending short waits late, and one from a wrong fix. The job stops at its first failing step, so each push showed only the next difference, and `make check` on the owner's Mac could not predict CI.

GitHub's `xcode-27` image, generally available since 2026-10-15, runs macOS 27.0.1 with Xcode 27.0, 27.1 and 27.2. Its default is 27.1 (27A9275), at `/Applications/Xcode_27.1.app`. The `macos-26` image has only Xcode 26.x. The owner's Mac has Xcode 27.1 (27A9275).

## Decision

- `.xcode-version` at the repository root holds the full Xcode version, `27.1`. It is the only place CI and the Makefile read the version from; AGENTS.md and README.md name it for people.
- CI's job runs on `runs-on: xcode-27`, the label for that version's major number.
  - Its "Select Xcode" step lists the runner's Xcodes and stops unless the file holds a version number, so that nothing else reaches `GITHUB_ENV`. It then sets `DEVELOPER_DIR` to `/Applications/Xcode_<version>.app/Contents/Developer`.
  - Its next step, `make xcode-check`, stops the job when the runner lacks that Xcode.
  - The steps after it are unchanged: `make lint`, `make test`, `make strings-in-sync` and `make ai-config-check`.
- `make xcode-check` compares the first line of `$(DEVELOPER_DIR)/usr/bin/xcodebuild -version`, without "Xcode ", with the file's content.
  - The match is exact, and the build number is not compared. On a mismatch, or when `xcodebuild` gives no version, the check fails and names both versions.
  - It calls `xcodebuild` by its full path, so the stand-in that `make test-log-check` puts on `PATH` never answers for it.
  - `make lint` and `make test` run it first, since their results depend on swift-format, the compiler and the SDK. `make check` keeps its four steps (ADR-FURL-2026-11-13-002).
- A move to another Xcode changes `.xcode-version`, `runs-on` too for a new major version, and the version AGENTS.md and README.md name, in one change, once GitHub's image has that Xcode. The owner's Mac and CI then move together.
- ADR-FURL-2026-11-13-002's revisit condition, CI runners that carry Xcode 27, now holds for CI, but its rules stay:
  - The project keeps the Xcode 16 format (`objectVersion 77`) and `swift-tools-version: 6.2`. Raising them is a decision of its own.
  - Code written for Xcode 26 stays: fixture helpers instead of force unwraps, expressions typed apart, and the SDK gate around `effectIsInteractive`. Nothing checks Xcode 26 any more.

## Rejected alternatives

- Keep CI on `macos-26`, and install Xcode 26.6 on the owner's Mac to run CI's steps before each push. That is a second toolchain to download and keep, for a configuration nobody builds or ships (owner option card).
- Fix only the build folder name in the Makefile. The next difference, starting with Xcode 26.6's `xcstringstool` output, would still show only on CI (owner option card).
- Take the newest Xcode on the `xcode-27` runner, as the old step did. That is 27.2 there while the owner builds with 27.1, and the drift returns unnoticed.
- Check the Xcode in `make build`. It would stop `make run` whenever Xcode updates itself.
- Add `xcode-check` to `make check` as a fifth step. That would change ADR-FURL-2026-11-13-002's rule, which fifteen files cite, while running it first in `lint` and `test` already covers `make check` and CI alike.

## Consequences

- `make check` on the owner's Mac runs what CI runs, with the same Xcode. Only the runner itself still differs: macOS 27.0.1 instead of the owner's 27.2, three virtual processors, and short waits that end late.
- When the App Store updates Xcode on the owner's Mac, `make lint` and `make test` stop with a message. They pass again once `.xcode-version` follows (with `runs-on` for a new major version), or once the old Xcode is selected again.
- The image's own default Xcode may move, and the job does not depend on it.

## Confirmation

- `make xcode-check` passes with Xcode 27.1, and fails with `XCODE_VERSION=26.6` or `DEVELOPER_DIR=/nonexistent`.
- `make test-log-check` passes.
- CI on pull request #1 selects Xcode 27.1 and passes every step.
- Review covers `.github/workflows/ci.yml`, `.xcode-version` and the Makefile.

## Revisit when

- GitHub's `xcode-27` image drops the Xcode that `.xcode-version` names.
- A later image carries the owner's next Xcode.
- GitHub stops offering macOS runners to this repository.
- The owner wants CI to check an older Xcode on purpose.
