---
id: ADR-FURL-2026-11-30-002
status: accepted
date: 2026-11-30
decision-makers: [owner]
scope: ["LICENSE", "README.md", "docs/brand/**", "NookBar/Assets.xcassets/AppIcon.appiconset/**"]
supersedes: []
superseded-by:
refs: ["owner option card 2026-11-30: 'github action vì mình sẽ open source nên không bị tính phí'", "owner option card 2026-11-30: 'MIT (Recommended)'", "owner option card 2026-11-30: 'Keep them out (Recommended)'", "owner option card 2026-11-30: 'Lucasvu Labs (Recommended)'", ADR-FURL-2026-10-21-002]
---

# NookBar's code is under the MIT License, and its name and artwork stay out of it

## Rule

Keep LICENSE GitHub's MIT text, changed only in its year and holder (2026, Lucasvu Labs), for NookBar's code and documentation. The NookBar name, the app icon and the files in docs/brand stay out of it, all rights reserved, as README › License says.

## Context

The repository had no licence file, so its code was all rights reserved and GitHub showed no licence: once public, nobody could legally reuse, change or redistribute it, and contributions would come without terms. On 2026-11-30 the owner said NookBar will be open source, and in option cards that day chose the MIT License, keeping the NookBar name, the app icon and the logos out of it, and Lucasvu Labs as the holder.

ADR-FURL-2026-10-21-002 bars copying third-party proprietary or copyleft code, and NookBar has no third-party code or package, so no other licence binds a file in the repository and any licence would fit. The choice does not lift that rule: NookBar still copies no third-party code.

## Decision

- `LICENSE` is GitHub's MIT template (`gh api licenses/mit --jq .body`) with the year 2026 and the holder Lucasvu Labs, the name the app's About window shows. Nothing else in it changes, so GitHub recognises it as MIT.
- The licence covers the code, tests, scripts, documentation, specs, decisions and reference material in the repository, except what the next point names.
- It does not cover the NookBar name or its artwork: the app icon in `NookBar/Assets.xcassets/AppIcon.appiconset/` and the icon and logo files in `docs/brand/` stay all rights reserved. README › License says so beside the link to `LICENSE`, and asks a fork or a copy that is distributed to use a name and an icon of its own.
- The README shows a licence badge that links to `LICENSE`, and CHANGELOG's `[Unreleased]` names the licence.
- The About window's "© 2026 Lucasvu Labs. All rights reserved." is not part of this record; changing it is a change to Info.plist text and its Vietnamese translation of its own.

## Rejected alternatives

- Apache-2.0: an explicit patent grant and a clause that grants no right to the name, at the cost of a much longer text; the owner chose MIT (option card).
- GPL-3.0: no closed-source fork, but relicensing would then need every contributor's consent; the owner chose MIT (option card).
- Writing the exception for the name and artwork into `LICENSE`: GitHub would no longer recognise the file as MIT.
- The owner's own name as the holder: personal data in every copy, while the app already names Lucasvu Labs (option card).
- No licence: a public repository whose code nobody may reuse, with contributions that come without terms.

## Consequences

- Anyone may use, change and redistribute NookBar's code, closed-source too, as long as the copyright and permission notice stays with it. A copy that is distributed needs a name and an icon of its own.
- Under GitHub's Terms of Service, a contribution to a repository with a licence notice comes in under that licence.
- Relicensing later needs the consent of everyone whose contribution has landed by then.

## Confirmation

Review: `LICENSE` differs from `gh api licenses/mit --jq .body` only in its copyright line. Once the repository is public, its About sidebar shows the MIT License. README › License names what the licence leaves out.

## Revisit when

The owner wants a patent grant, copyleft or a trademark policy, or a file under another licence would join the repository.
