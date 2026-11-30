---
id: ADR-FURL-2026-11-30-001
status: accepted
date: 2026-11-30
decision-makers: [owner]
scope: ["*"]
supersedes: [ADR-FURL-2026-11-03-002]
superseded-by:
refs: ["owner 2026-11-30: 'cần sửa lại hết những cái release trước đó để đúng kiến trúc giùm anh'", "owner option card 2026-11-30: 'Ad hoc + ADR mới (Recommended)'", "owner option card 2026-11-30: 'github action vì mình sẽ open source nên không bị tính phí'", "owner option card 2026-11-30: 'Chỉ tiếng Anh (Recommended)'", SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-03-002, ADR-FURL-2026-11-13-002, ADR-FURL-2026-11-23-001]
---

# NookBar is a native Swift app for macOS 26 and later, released on GitHub as ad hoc builds until a Developer ID exists

## Rule

Build NookBar in Swift (AppKit; SwiftUI for Settings) for macOS 26 and later, outside the Mac App Store, without the App Sandbox. Until a Developer ID exists, release.yml builds each tag's release files ad hoc with the Hardened Runtime, not notarized, never with the owner's identity.

## Context

ADR-FURL-2026-11-03-002 said that releases are signed with a Developer ID and notarized. The owner has no Developer ID, only the Apple Development certificate of a personal team that signs local builds (ADR-FURL-2026-11-13-002). So 0.1.0, 0.2.0 and 0.3.0 were tagged without a file to download: 0.2.0 and 0.3.0 have GitHub releases with notes only, and 0.1.0 has no release. A `make release` build is no release file either: Xcode adds `get-task-allow` to builds made outside an archive, so debuggers may attach to it, and it keeps its symbols (34 MB instead of 11).

On 2026-11-30 the owner pointed at two other apps' GitHub releases, which ship a disk image for Apple silicon, one for Intel and a universal build, and asked for the same, for instructions on how to install NookBar, and for every earlier release to be fixed. In option cards that day the owner chose ad hoc signing with this record, GitHub Actions to build the files, since the repository will be open source and Actions minutes are free for public repositories, and a README in English only.

## Decision

- Restated from ADR-FURL-2026-11-03-002: Swift. AppKit owns `NSStatusItem` work, the secondary bar windows, events and Accessibility code; SwiftUI draws Settings and onboarding. The minimum is macOS 26.0; test on macOS 26 and on the current release (macOS 27 on the owner's Mac). NookBar ships outside the Mac App Store, without the App Sandbox. Version 1 has no server, account or telemetry. Automatic updates come with a release spec of their own, and an updater such as Sparkle 2 is a dependency that needs the owner's word.
- Release files: `.github/workflows/release.yml` builds each pushed tag `vX.Y.Z`, and on Run workflow an earlier tag with the scripts of the branch it runs on, on GitHub's `xcode-27` runner with the Xcode that `.xcode-version` names (ADR-FURL-2026-11-23-001). `scripts/package-release.sh` makes one `xcodebuild archive` for each of arm64, x86_64 and both, signed ad hoc (`CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=`) with the Hardened Runtime and without `get-task-allow`. It checks each app with `scripts/check-dist-app.sh` and with the tag's own `scripts/check-release-bundle.sh`, then packs `NookBar_X.Y.Z_<arch>.dmg` and `NookBar_X.Y.Z_<arch>.zip` and writes `SHA256SUMS.txt`. Only then does `scripts/publish-release.sh` attach the seven files to the tag's release. A release that does not exist yet is made from the tag's CHANGELOG section, with a Download section on top; an existing one keeps its notes and gets the Download section on top. `make dist` builds the same files on a Mac.
- Not notarized: macOS blocks the first open of each download, and the README and the release notes say how to open it anyway. macOS keys Accessibility and Screen Recording to the code signature, and an ad hoc signature changes with every build, so users grant them again after each update.
- No certificate, team ID or identity name reaches GitHub or a release file. The workflow holds `contents: write` for its one job, checks the tag before anything else, and passes it to the shell only through the environment.
- ADR-FURL-2026-11-13-002 still governs local builds, signed through `Config/Signing.xcconfig` with the Apple Development identity that `Config/Local.xcconfig` names. The alternative it rejected, a Release built ad hoc until a Developer ID team exists, was about the local Release build and the grants it would lose at every build, and still holds for it. Its consequence that shipping NookBar needs a Developer ID now points here.
- Once a Developer ID exists, release files are signed with it and notarized, and a record supersedes this one.

## Rejected alternatives

- Signing the release files with the owner's Apple Development identity: grants would survive updates, but the team ID would sit in every published file, and development certificates are not meant for distribution (owner option card).
- Waiting for a Developer ID: the releases would stay without files (owner option card).
- Building on the owner's Mac with `make dist` and uploading by hand: no Actions minutes, but the owner chose Actions since the repository will be public (owner option card).
- Releasing what `make release` builds: it carries `get-task-allow` and its symbols.
- One universal archive split with `lipo -thin` and signed again by hand: that would repeat Xcode's signing outside Xcode.
- A third-party action to publish the release: a dependency for what `gh`, on every runner, already does.
- Linux, Windows and Android files, updater signatures and an `updater.json`, as the two Tauri apps ship: NookBar is a native macOS app with no updater.

## Consequences

- Users approve each new download once in System Settings › Privacy & Security, and grant Accessibility again after each update.
- Pushing a `vX.Y.Z` tag publishes its release and files, so the owner's word for a tag is also the word for its release (`AGENTS.md` › Git).
- GitHub-hosted runners cost nothing while the repository is public; were it private again, each run would count macOS minutes ten times against its owner's allowance.
- No build has been tried on an Intel Mac or on macOS 26 yet, and the README and the release notes say so.

## Confirmation

`scripts/check-dist-app.sh` runs on every build (signed ad hoc, no team, the Hardened Runtime, the entitlement allow-list, the architectures, the versions, macOS 26.0). `make release-scripts-check` checks the release notes, the publishing step with a stand-in for `gh`, the workflow's permissions and expressions, and the file names in the README. `make sign-check CONFIG=Release` checks local Release builds (`LSMinimumSystemVersion` 26.0, the Hardened Runtime). Review of the Xcode project keeps the App Sandbox off.

## Revisit when

The owner sets up a Developer ID team (sign and notarize, and perhaps an updater), Apple ships a public API for managing other apps' menu bar items, the owner wants older macOS releases back or a reduced Mac App Store edition, or GitHub's macOS runners change.
