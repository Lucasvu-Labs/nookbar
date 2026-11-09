# Security review: NookBar

Read this when a change touches anything below. Each item says what holds today or what the first change in that area must bring, and what counts as a finding.

## Other apps' menu bar items
- NookBar must never leave an item out of view: quitting, SIGTERM and a crash leave every item shown; after a crash NookBar starts with every zone shown. A path that can end with an item hidden and NookBar gone is a finding.
- Items are told apart by what Accessibility reports for them, never by process or window owner: since macOS 26 Control Center owns every status item window (ADR-FURL-2026-11-06-001). A layout saved while items are known only by position is a finding.
- NookBar changes no other app's preferences or files.
- Other apps are read through Accessibility only in NookBarScanner, through `NookBarScanning`, and only read: no action, attribute change or event (ADR-FURL-2026-11-08-001, `ScanBoundaryTests`, `make sign-check CONFIG=Release`). An Accessibility call into another app from the app's process, or one that changes an element, is a finding.

## Events and Accessibility
- Every synthetic event NookBar posts carries its one tag, defined once in `NookBarCore`, and only `EventDragger` creates or posts one: left mouse ⌘-drags, with Accessibility and `CGPreflightPostEventAccess`, released at their start on a Space change, an error or quit (ADR-FURL-2026-11-08-003), and delegated clicks, one down and up with no modifier flags at an item a reading after a lease shows, never during a drag or while NookBar moves items (ADR-FURL-2026-11-09-001; `ScanBoundaryTests`, `EventDraggerTests`, `ClickDelegatorTests`). An untagged event, an event posted elsewhere, a button that can stay down after a drag or a click ends, a click at an item no reading after the lease placed, or code that acts on events it did not post as if it had, is a finding.
- No test or script posts an event on the owner's Mac: unit tests inject the poster, and Debug and measure builds record their drags and refuse delegated clicks unless started with `-NookBarDrags post` (`make run DRAGS=post`), which only the owner passes while watching; `make smoke` and `make measure` pass `-NookBarDrags record` as well. A run that could drag or click another app's item without the owner watching is a finding.
- Global shortcuts are Carbon hotkeys, registered without the exclusive option in `CarbonHotkeys` alone, and the pointer's reveal of Hidden uses global and local `NSEvent` mouse monitors that drop tagged events: no event tap, IOHID manager or global key monitor, so no Input Monitoring (PERM-06; `PermissionBoundaryTests`, `HotkeyBoundaryTests`); the shortcut recorder watches keys with a local monitor only while a row records. The Debug hotkey bench of `make smoke`, profiles included, sends `kEventHotKeyPressed` only to NookBar's own event target. A global key monitor, a Carbon event call outside `CarbonHotkeys` and the bench, or a reveal that acts on a tagged event, is a finding.
- Accessibility and Screen Recording are asked for only by the feature that needs them, with the reason shown first, through `SystemPermissions` alone and only on a press of Allow… (ADR-FURL-2026-11-07-001, `PermissionBoundaryTests`). A prompt at launch, a status read that can prompt, or a probe that raises one, is a finding.
- The menu bar is captured only with Show item pictures on and Screen Recording granted, with every zone shown, and kept in memory only; a capture that ends after the zones began to collapse is dropped (BAR-02). A capture written to disk or logged, or one taken without the setting or the permission, is a finding.
- NookBar registers as a login item only when the user turns Open at login on (LOGIN-02). A registration at launch, in a test or in `make smoke`, is a finding.

## Private macOS APIs
- Each private call (window server, private frameworks, private selectors) sits behind one adapter in `NookBarPlatform` with a public-API fallback, is loaded at run time and fails closed, and is listed in the spec. A private call outside that adapter, or without a fallback, is a finding.

## Processes, XPC and scripts
- NookBarScanner answers only the app that embeds it (launchd scopes the service to the bundle); the client requires the service's code-signing identifier, times out and keeps the app running when the service hangs or dies. The scan's messages are NSSecureCoding classes decoded with an allow-list, and the app cuts the reply to 512 elements and 256 characters per string again as it decodes; a reply decoded without them is a finding.
- A shell-command rule runs only with an approval verified for its exact command, as `zsh -f` with a fixed environment (ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006). The restart helper is a fixed `/bin/sh` script with the process ID, the bundle path and the new copy's arguments (only a Debug build's data folder, and `-NookBarDrags post` only when the copy posts) as positional parameters, never interpolated into the script.

## Settings, data and logs
- Settings live in NookBar's own defaults domain and its Application Support folder; tests use their own suites. A test or script that writes the real domain is a finding.
- Data files live in NookBar's Application Support folder, written whole with mode 0600 in a 0700 folder; only Debug and measure builds take `-NookBarDataFolder` (ADR-FURL-2026-11-06-002). A script or test that writes the real folder is a finding.
- Import… of profiles reads only the file the user picked, refuses it by its size over 1 MB before reading it, and takes it all or nothing through `ProfileTransfer` (format, version, names, keys, symbols, 50 profiles and 500 keys at most, new IDs, unknown fields ignored); it writes `profiles.json` only, never a rule, a shell command or a setting, and changes no profile in use (PROF-04, `ProfileTransferTests`, `ProfileFileAccessTests`). An import that reads past the limit, takes part of a file, or brings anything but profiles, is a finding.
- Logs go through `NookBarLog` and show in public only counts, durations, enum cases, versions and error domains with codes; item titles, names, paths, URLs, commands and other apps' text are logged private or not at all (DIAG-03, `LogPrivacyTests`), and Quick Search's query, items' shortcut keys and profiles' names never (SEARCH-11; `make smoke` types a canary into Quick Search and names a profile with one). NookBar opens no network connection (DIAG-05, `NetworkBoundaryTests`).

## Project, entitlements and signing
- App Sandbox stays off; any new entitlement, Info.plist usage description or Hardened Runtime exception needs the owner's word and a record.
- `Config/Local.xcconfig` is never committed; Release keeps the Hardened Runtime.

## Agent config
- `.claude/settings.json` keeps attribution off and denies `tccutil`, `killall`, `pkill`, `make reset-permissions` and `make reset-data`; every MCP server has a rule. `make ai-config-check` enforces both.
