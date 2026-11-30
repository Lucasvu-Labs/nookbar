---
id: ADR-FURL-2026-10-22-006
status: accepted
date: 2026-10-22
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarCore/ShellLaunch.swift", "NookBarKit/Sources/NookBarPlatform/ShellCommandRunner.swift", "NookBarKit/Sources/NookBarUI/RulesController.swift", "NookBarKit/Sources/NookBarUI/RuleEditor.swift", "NookBarKit/Sources/NookBarUI/RulesPane.swift", "NookBarKit/Sources/NookBarCore/Rules.swift", "NookBarKit/Sources/NookBarCore/RuleEditing.swift"]
supersedes: []
superseded-by:
refs: ["owner answer 2026-10-22: Accept ADR-FURL-2026-10-22-006 as written.", "NookBar delta code review 2026-10-22, findings 1 and 2", "ADR-FURL-2026-10-22-005"]
---

# NookBar approves only commands the user typed or read whole, and runs them as zsh -f with a fixed environment

## Rule

Approve a command only when the user typed it in the editor or read it whole in the Approve sheet, never one with control, format or separator characters. Run approved commands as zsh -f with a fixed PATH, HOME, USER, LOGNAME and LANG, never NookBar's environment.

## Context

ADR-FURL-2026-10-22-005 signs the commands the user approves, and its review found two ways around the signature.
- The runner started `/bin/zsh -c` with NookBar's environment. zsh reads `$ZDOTDIR/.zshenv`, normally `~/.zshenv`, even for `-c`, so any program running as the user could append to that file, or set `PATH` or `ZDOTDIR` with `launchctl setenv`, and run its own code inside every approved command with NookBar's permissions.
- The editor approved whatever command a rule held when the user saved it, even after only a rename, in a one-line field that could hide the end of the command. The approval prompt showed the raw text, where newlines, bidirectional overrides or zero-width characters can disguise it.

## Decision

- `ShellScriptRunner.makeProcess` runs `/bin/zsh -f -c <command>`; `-f` skips every startup file except the root-owned `/etc/zshenv`. The environment is set, not inherited: `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `HOME`, `USER` and `LOGNAME` from the user database (`getpwuid`), and `LANG=en_US.UTF-8`. The command starts in the home folder.
- `ScriptCheck.canApprove` accepts a command of 1 to 2,000 characters with no control, format, line or paragraph separator, private-use or unassigned characters. Nothing else can be approved, in the editor or the sheet.
- The editor (`RulesController.saveEdited`) approves a command only when the user typed it there, or when the rule already held a valid approval for that same command. A command another program wrote stays Not approved after a rename and needs the Approve sheet (`RulesController.approve`). The sheet shows the command monospaced, wrapped and scrollable, and Approve has no Return shortcut. The editor's command field wraps over up to six lines.

## Rejected alternatives

- Keep zsh's startup files and NookBar's environment, so aliases and Homebrew tools work: that is the way around the approval the review found.
- Run commands with `/bin/sh` or a login shell: `sh` on macOS is zsh or bash in POSIX mode and reads `ENV`, and a login shell reads more startup files, not fewer.
- Allow only printable ASCII: it would refuse Vietnamese and other text in commands such as `pgrep -x 'Trình duyệt'`.

## Consequences

- Commands find only the system's own tools; Homebrew and other tools need their full path, and the editor says so.
- The approval covers the command text, not the files it runs: `sh ~/bin/check.sh` trusts whatever `check.sh` holds when it runs.
- Characters that only look alike, such as a Cyrillic letter that looks Latin, are allowed; the sheet asks the user to approve only commands they wrote or trust.

## Confirmation

`ShellScriptRunnerTests` (fixed arguments and environment; a planted `.zshenv` runs without `-f` and not with it; outcomes), `RulesTests.approvableCommands`, and `RulesControllerTests.editorApprovesTypedCommands` and `hiddenCharacters`. Mutation checks: dropping `-f`, inheriting the environment, allowing format characters or approving renamed commands each fails a test.

## Revisit when

Rule commands need the user's shell setup (then add an explicit per-rule `PATH`, never inherited files), or NookBar gains a way to sign the scripts a command runs.
