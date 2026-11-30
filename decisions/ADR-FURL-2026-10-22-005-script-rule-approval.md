---
id: ADR-FURL-2026-10-22-005
status: accepted
date: 2026-10-22
decision-makers: [owner]
scope: ["NookBarKit/Sources/NookBarPlatform/CommandApprovals.swift", "NookBarKit/Sources/NookBarCore/RuleEditing.swift", "NookBarKit/Sources/NookBarUI/RulesController.swift", "NookBarKit/Sources/NookBarUI/RulesPane.swift", "NookBarKit/Sources/NookBarCore/Rules.swift", "NookBarKit/Sources/NookBarCore/Ports.swift"]
supersedes: []
superseded-by:
refs: ["owner answer 2026-10-22: Yes, add Keychain approval for NookBar's shell-command rules now", "NookBar rewrite code review, finding 11", "https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains"]
---

# Shell-command rules run only with an approval signed by the key in NookBar's keychain item

## Rule

Run a rule's shell command only when its approval is NookBar's HMAC-SHA256 over that exact command under the key in NookBar's keychain item. Approve only where the user sees the command (the editor's Save, the Approve prompt), never on the on/off toggle.

## Context

Script rules come from `rules.json` in NookBar's data folder. Any process running as the user can write that file, and the commands run with the Accessibility and Screen Recording access the user granted NookBar (finding 11 of the rewrite's code review). The spec first listed this as an open risk; the owner asked for approval through the keychain. NookBar is not sandboxed and has no provisioning profile yet, so it cannot use the data protection keychain: TN3137 says its access groups come from entitlements that a provisioning profile must authorize, and without them the calls fail with `errSecMissingEntitlement`.

## Decision

- `CommandApprovals` (NookBarPlatform) signs `com.lucasvu-labs.nookbar.script-rule.v1`, a newline and the command with HMAC-SHA256 under a random 256-bit key. The key is a generic password in the login keychain (service `com.lucasvu-labs.nookbar`, account `script-rule-approval-key`), made at the first approval; checking an approval never makes one. The key stays in memory once read.
- The approval lives in the rule as `ScriptCheck.approval`. A changed command, a missing or malformed approval, or a different key fails the check, which compares in constant time.
- `RulesController` checks every script rule whenever its sources restart, before the first run. It runs nothing it cannot verify, lists unapproved rules for Settings and logs once per enabled rule.
- Settings approves in the two places where the command is in view: Save in the rule editor, and Approve… on a rule marked Not approved, which shows the whole command first. A rule deleted while the keychain is asked is not saved back.

## Rejected alternatives

- Keep the risk open, as the spec first did: the owner asked for the approval.
- Approve on every save, the on/off toggle included: the toggle shows no command, so it would approve whatever another program wrote.
- Keep a list of approved digests in a keychain item: the same protection plus a shared list to keep in step, while an approval stored in the rule goes away with the rule.
- Use the data protection keychain now: it needs a provisioning profile NookBar does not have yet.

## Consequences

- A command written into `rules.json`, or changed there, does not run until the user approves it in Settings. The rule shows Not approved and the log says so once.
- macOS asks the user before another app reads the key. Whether another app can delete or replace the item without asking is not confirmed; if it can, a program that targets NookBar on purpose could plant its own key and sign its own commands. The data protection keychain closes that gap.
- Builds signed only to run locally change identity with every build, so macOS may ask once per build before NookBar reads its key.
- A `rules.json` copied from another Mac needs its commands approved again, since the key differs.
- A program running as the user can also put a keychain of its own first in the keychain search list (`security list-keychains -s`), holding an item under NookBar's service and account, and NookBar would read that key. So until the key moves to the data protection keychain, the approval stops opportunistic edits of `rules.json`, not a program that targets NookBar.
- Which commands can be approved, and how approved commands run, is in ADR-FURL-2026-10-22-006.

## Confirmation

`CommandApprovalsTests` (exact command, other key, no key made by checking, refusal, one key under concurrency) and the approval tests in `RulesControllerTests`. Review keeps approval out of `RulesController.save` and the toggle.

## Revisit when

NookBar has its Developer ID team and a provisioning profile: move the key to the data protection keychain. Also revisit when rules can be imported, which must leave approvals unset.
