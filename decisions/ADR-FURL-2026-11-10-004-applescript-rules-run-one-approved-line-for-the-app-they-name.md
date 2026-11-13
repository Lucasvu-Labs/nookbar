---
id: ADR-FURL-2026-11-10-004
status: accepted
date: 2026-11-10
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/Rules.swift", "NookBarKit/Sources/NookBarCore/RuleEditing.swift", "NookBarKit/Sources/NookBarCore/ShellLaunch.swift", "NookBarKit/Sources/NookBarCore/Permissions.swift", "NookBarKit/Sources/NookBarCore/Ports.swift", "NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift", "NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift", "NookBarKit/Sources/NookBarPlatform/CommandApprovals.swift", "NookBarKit/Sources/NookBarPlatform/SystemSettingsPanes.swift", "NookBarKit/Sources/NookBarUI/RulesController.swift", "NookBarKit/Sources/NookBarUI/RulesPane.swift", "NookBar/NookBar.entitlements", "NookBar.xcodeproj/project.pbxproj", "NookBar/InfoPlist.xcstrings", "scripts/check-release-bundle.sh", "docs/specs/nookbar-v1.md"]
supersedes: []
superseded-by:
refs: [SPEC-FURL-2026-11-10-006, SPEC-FURL-2026-11-10-005, RULE-14, RULE-11, RULE-12, RULE-16, PERM-07, ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-07-001, ADR-FURL-2026-11-09-002, "owner option card 2026-11-10: 'Làm theo đề xuất' for Q1 of SPEC-FURL-2026-11-10-005: a one-line script, one target app named in the rule, Automation asked through SystemPermissions with AEDeterminePermissionToAutomateTarget on Allow…, the background check only once the target allows it; the risks of a script that targets another app and of the user's scripting additions stay"]
---

# AppleScript rules run one approved line through osascript, only for the app they name and only once it allows Automation

## Rule

Run an AppleScript rule only with an approval of its exact script and target, as zsh -f that execs osascript with NookBar's fixed wrapper and both as arguments, after a prompt-free check finds the target running and allowing Automation. Ask for Automation only on Allow…, in SystemPermissions.

## Context

RULE-14 asks for a rule that fires when an AppleScript returns true. Slice 14 (SPEC-FURL-2026-11-10-005) left it out: as the product spec wrote it, an `osascript` child with a script of several lines would break ADR-FURL-2026-10-22-006 (only one line without hidden characters is approved, and approved text runs as `zsh -f`), and a script in the background could make macOS ask for Automation at any time, which breaks ADR-FURL-2026-11-07-001 (macOS asks only when the user presses Allow…). The owner chose the proposal on 2026-11-10.

macOS answers `AEDeterminePermissionToAutomateTarget` only for a running app (`procNotFound`, -600, otherwise). Asked not to prompt, it tells "not asked yet" (-1744) from "denied" (-1743); asked to prompt, it blocks its caller until the user answers. A Release build with the Hardened Runtime needs `com.apple.security.automation.apple-events` to send Apple events, and macOS shows its Automation prompt only to an app whose Info.plist holds `NSAppleEventsUsageDescription` (PERM-07). macOS holds the app responsible for the Apple events of a child process it starts, such as `osascript`; the owner's check confirms it on this Mac.

## Decision

- A rule names one target app by bundle identifier and holds one line of AppleScript. The script is approved as ADR-FURL-2026-10-22-006 approves a command: 1 to 2,000 characters, no hidden character, typed in the editor or read whole in Approve…. It is signed as ADR-FURL-2026-10-22-005 signs one, under the same key, with its own context: `com.lucasvu-labs.nookbar.applescript-rule.v1`, the target and the script, each on a line of its own, so an approval of a shell command, or of the same script for another target, never verifies. A change of the target alone leaves the rule not approved until Approve… shows the script with the new target. Shell approvals sign the same bytes as before.
- Each check, at once and then each 1 to 1,440 minutes after the last ended, first reads Automation for the target without a prompt, off the main thread. Only an allowed target runs the script. A target that is not running, not asked, denied or answers anything else counts as false and runs nothing. NookBar remembers, while it runs, the last answer for each target that was allowed, not asked or denied; while that answer is not asked or denied, the rule shows Needs Automation access with Allow…, counts as waiting, and logs one skip a launch.
- The script runs through `ShellCommandRunner` as ADR-FURL-2026-10-22-006 runs a command: `/bin/zsh -f -c` with the fixed environment, a process group of its own, `/dev/null`, SIGTERM after 10 s and SIGKILL 1 s later, every group killed as NookBar quits. The shell's command string is NookBar's fixed text, `exec /usr/bin/osascript` with a fixed wrapper program; the target and the script follow as positional parameters, so the shell never parses either. The wrapper stops with -600 when the target is no longer running, so a check never opens it; runs the script with `run script`; and exits 1 when the result is false, a non-zero integer, or no result at all. The check is true only for exit 0, and the rule fires on a check that turns true.
- NookBar asks for Automation only in `SystemPermissions.swift`, the only file of the shipped code that holds `AEDeterminePermissionToAutomateTarget`, only when the user presses Allow… on the rule, off the main thread, and never twice while one request for that app waits. Allow… opens System Settings at Automation once macOS answers denied, and asks nothing while the target is not running. Automation keeps no record in `settings.json`: macOS's own answer tells not asked from denied, the condition ADR-FURL-2026-11-07-001 names to revisit its records, which stay for Accessibility, Screen Recording, Location and Bluetooth. When the answer turns allowed, through Allow… or when NookBar comes forward after System Settings, the rule checks at once.
- The app is signed with `com.apple.security.automation.apple-events`, and its Info.plist holds `NSAppleEventsUsageDescription`, with Vietnamese in `InfoPlist.xcstrings`; NookBarScanner holds neither. `make sign-check CONFIG=Release` checks both.
- The log and `rule-log.json` name no script, target or result: `AppleScript check: <outcome>`, `Asked macOS for automation`, `Approved an AppleScript`.

## Rejected alternatives

- Scripts of several lines, as the product spec first wrote: line breaks would have to be approved, which ADR-FURL-2026-10-22-006 refuses because they can hide what runs.
- Let a background run raise macOS's prompt for the target: macOS would ask at any time, without the user's press (ADR-FURL-2026-11-07-001).
- Read the script's result from osascript's output: a pipe in the child breaks "no descriptor but `/dev/null`"; the wrapper gives the result as the exit status instead.
- Run the script inside NookBar with NSAppleScript: it runs on the main thread, cannot be stopped after 10 s, and loads scripting additions into NookBar itself.
- Find the apps a script talks to by reading it: AppleScript can name an app in many ways (`application id`, raw event codes, `run script`), so such a check would give false comfort.
- Spawn `osascript` without zsh: it reads no startup file either, but ADR-FURL-2026-10-22-006 runs approved text as `zsh -f`, and the owner chose to keep that record.
- Keep an asked and a seen-granted record per target in `settings.json`: macOS already tells not asked from denied, so the records would change nothing the user sees.

## Consequences

- Two risks the owner accepted stay: an approved script that sends events to another app than the one it names can make macOS ask for that app during a background check, and scripting additions the user installed load into `osascript`. The editor says the first.
- A rule waits while its target is not running, and macOS asks once per target app.
- The Release build carries one more entitlement; Debug builds signed ad hoc lose the Automation answer at every rebuild, as they lose their other grants.
- The wrapper and the real prompt run only with the owner watching; the tests use a spawner that starts nothing and Automation answers in memory.

## Confirmation

`AppleScriptRuleTests` (the trigger, the edit checks, the signed messages, the launch's exact arguments with the script outside the command string), `RuleEngineTests`, `RuleLogTests`, `RulesControllerTests` (approval paths, checks gated by Automation, the remembered answer, Allow…, the skip once a launch, firing on a turn to true), `ShellCommandRunnerTests`, `CommandApprovalsTests`, `SystemPermissionsTests` (reads never ask; only the request asks), `PermissionBoundaryTests` (the prompting call in one file; the Apple Events keys in the app only), `RuleBoundaryTests`, smoke step 18 and `make sign-check CONFIG=Release`.

## Revisit when

A rule needs a script of several lines or a script file, macOS answers Automation for apps that are not running, NookBar can sign the scripts it runs, or the owner wants the script's result or errors read.
