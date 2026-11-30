# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem. Report it privately through GitHub instead: on this repository, open Security › Report a vulnerability, or go straight to [the private report form](https://github.com/lucasvu1302/nookbar/security/advisories/new). The report stays between you and the maintainer until a fix is out.

Say which NookBar version and macOS version you used, what an attacker could do, and how to reproduce it.

## Supported versions

NookBar is in early development, at version 0.x. Only the latest release gets fixes.

## What NookBar does on your Mac

- It opens no network connection.
- Only its NookBarScanner helper reads other apps' menu bar items, through Accessibility. It presses an item only when you ask NookBar to click that item and the item has no room on the menu bar.
- A rule's shell command or AppleScript runs only after you approved its exact text.
- It keeps its data in `~/Library/Application Support/com.lucasvu-labs.nookbar`, readable only by you.
- Release builds are signed ad hoc and not notarized. Check a download against `SHA256SUMS.txt`, as [README › Install](README.md#check-a-download) shows.
