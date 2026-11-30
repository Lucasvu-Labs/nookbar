<p align="center"><img src="docs/brand/nookbar-icon-1024.png" width="128" alt="NookBar app icon"></p>

<h1 align="center">NookBar</h1>

<p align="center"><b>Tidy up your Mac's menu bar.</b><br>
Hide the menu bar items you rarely use, reach them in one click, and give the bar a look of your own. For macOS 26 and later.</p>

<p align="center">
  <a href="https://github.com/lucasvu1302/nookbar/releases/latest"><img src="https://img.shields.io/github/v/release/lucasvu1302/nookbar?label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-0071E3" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-universal-555555" alt="Apple silicon and Intel">
  <a href="https://github.com/lucasvu1302/nookbar/actions/workflows/ci.yml"><img src="https://github.com/lucasvu1302/nookbar/actions/workflows/ci.yml/badge.svg?branch=develop" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-555555" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#install"><b>Download</b></a> ·
  <a href="#features">Features</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#troubleshooting">Help</a> ·
  <a href="docs/development.md">Build from source</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-bar-zones-dark.png">
    <img src="docs/images/menu-bar-zones.png" width="760" alt="NookBar's Settings with the menu bar's items in three zones: Visible, Hidden and Always Hidden">
  </picture>
</p>

> [!NOTE]
> NookBar is in early development, at version 0.x. Its builds are signed ad hoc and not notarized by Apple, and it has been tried only on Apple silicon Macs with macOS 27 so far.

## Features

### Hide what you rarely use

NookBar sorts the items of your menu bar into three zones:

| Zone | When its items show |
| --- | --- |
| **Visible** | Always |
| **Hidden** | When you click NookBar's icon |
| **Always hidden** | When you Option-click NookBar's icon |

Click NookBar's icon to show the zones, then ⌘-drag an item to the left of a divider to put it in that zone. Or drag items between the zones in Settings › Menu Bar, as in the picture above. A zone you opened folds away again a few seconds after you leave the menu bar, and quitting NookBar, or a crash, brings every item back into view.

### A shelf for what does not fit

When the hidden items do not fit beside the front app's menus, as on a MacBook with a notch, a click on NookBar's icon opens them in a shelf just below the menu bar. Click an item there and its menu opens as usual.

<p align="center"><img src="docs/images/secondary-bar.png" width="269" alt="NookBar's secondary bar with four hidden items and a group"></p>

### Find any item by typing

Press ⌘⇧Space and type part of an item's name. Return opens its menu, and ⌥Return right-clicks it. With a shortcut of your own, you can also step through the menu bar's items with the arrow keys.

<p align="center"><img src="docs/images/quick-search.png" width="680" alt="Quick Search listing the menu bar items that match ex, with their zones and shortcuts"></p>

### A profile for each part of your day

Save arrangements such as Everyday, Work or Presenting, and switch between them from NookBar's menu, with a shortcut or with a macOS Focus. Focus Mode keeps only the items you pick in view, and Clean Setup tucks everything away for a screen recording.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/profiles-dark.png">
    <img src="docs/images/profiles.png" width="700" alt="Settings › Profiles with three profiles: Everyday, Work and Presenting">
  </picture>
</p>

### Rules that change the bar for you

Show a zone or switch to a profile when an app opens or comes to the front, the battery runs low, you join a Wi-Fi network, a Bluetooth device connects, or during the hours you choose. A shell command or an AppleScript in a rule runs only once you approved its exact text.

<p align="center"><img src="docs/images/rules.png" width="700" alt="Settings › Rules with rules for an office Wi-Fi, a shell check for Slack and work hours"></p>

### A menu bar that looks like yours

Pick one of six presets, or paint the menu bar with a colour, a gradient, a material or Liquid Glass: as one bar, as two capsules, or as a pill behind each item, with rounded corners, a border, a shadow and Notch Blackout on a MacBook. Each display and each profile can have a look of its own, and painting the bar changes no setting of macOS.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/appearance-dark.png">
    <img src="docs/images/appearance.png" width="700" alt="Settings › Appearance with six presets: macOS Look, Studio Cobalt, Obsidian Split, Frosted Pills, Notch Stealth and Warm Sunset">
  </picture>
</p>

### And more

- Global shortcuts for each action, each profile and each item, with no Input Monitoring permission.
- AppleScript, Shortcuts actions and `nookbar://` links.
- Spacers, groups and widgets of your own in the menu bar.
- Remembers each display, and can keep your items right of a MacBook's notch.
- The spacing between all menu bar items, from 2 to 16 points, written only when you press Apply Spacing.
- No network connection, ever. English and Vietnamese.

## Install

NookBar needs macOS 26 or later.

### 1. Download

Open the [latest release](https://github.com/lucasvu1302/nookbar/releases/latest) and, under Assets, download the disk image for your Mac:

| Your Mac | File |
| --- | --- |
| Apple silicon (M1 or later) | `NookBar_<version>_arm64.dmg` |
| Intel | `NookBar_<version>_x86_64.dmg` |
| Not sure, or several Macs (universal) | `NookBar_<version>_universal.dmg` |

Apple menu › About This Mac shows your Mac's chip: Apple M1 or later, or an Intel processor. In Terminal, `uname -m` prints `arm64` or `x86_64`. Each disk image also comes as a `.zip` of the same name, and `SHA256SUMS.txt` holds the checksums of all six files.

### 2. Install

Open the disk image, drag NookBar onto Applications, and eject the disk image. With the zip, double-click it and move NookBar.app into Applications. Open NookBar from Applications, not from the disk image or Downloads.

### 3. Open it the first time

NookBar's builds are signed ad hoc and not notarized by Apple, so the first time you open a new download, macOS refuses because it cannot verify NookBar. To open it anyway:

1. Choose Done.
2. Open System Settings › Privacy & Security, scroll down to Security, and click Open Anyway beside the line about NookBar.
3. Enter your password or use Touch ID, then choose Open Anyway.

macOS remembers your choice for that copy. Instead, before the first open, you can clear the quarantine flag the download carries:

```bash
xattr -dr com.apple.quarantine /Applications/NookBar.app
```

### Check a download

In the folder that holds the files you downloaded and `SHA256SUMS.txt`, run:

```bash
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

Each file you have prints `OK`.

### Download with the GitHub CLI

```bash
gh release download --repo lucasvu1302/nookbar --pattern 'NookBar_*_universal.dmg' --pattern SHA256SUMS.txt
```

`gh` does not mark the files it downloads with the quarantine flag, so step 3 is not needed for them.

## Quick start

1. **Open NookBar** from Applications. Its welcome window shows where its icon sits in the menu bar and offers two permissions: Accessibility, which NookBar needs to read, move and click menu bar items, and Screen Recording, for pictures of the items. NookBar asks only when you press Allow…, and showing and hiding items work without either.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/welcome-permissions-dark.png">
    <img src="docs/images/welcome-permissions.png" width="600" alt="NookBar's welcome window offering Accessibility and Screen Recording">
  </picture>
</p>

2. **Find NookBar's icon** near the right end of the menu bar.
3. **Hide what you rarely use:** click the icon to show the zones, then ⌘-drag items to the left of a divider, or drag them between the zones in Settings › Menu Bar.
4. **Reach them again:** click the icon to show Hidden, Option-click it to show Always hidden too, and right-click it for its menu: your profiles, Focus Mode, Clean Setup, Settings… and Quit NookBar.
5. **Search:** press ⌘⇧Space and type part of an item's name.

NookBar asks for Location, Bluetooth or Automation only when a rule you made needs it, and its global shortcuts need no Input Monitoring. [Developing NookBar › Permissions](docs/development.md#permissions) has the details.

## Update

NookBar does not update itself, and it opens no network connection. To update it:

1. Quit NookBar: right-click its icon and choose Quit NookBar.
2. Download the new version as in [Install](#install), and replace NookBar in Applications with it.
3. Open it, and approve it as in step 3 of Install.

Your settings, profiles and rules stay in NookBar's data folder. Every build is signed ad hoc, so macOS treats each update as a new app for its permissions: NookBar may show Accessibility as not allowed while System Settings still shows it on. Open System Settings › Privacy & Security › Accessibility, select NookBar and remove it with −, then press Allow… in NookBar's Settings › Permissions and add it again. Do the same for Screen Recording if you use item pictures.

The same goes for your rules. If you approved a shell or AppleScript rule, the new NookBar asks macOS for the key in your login keychain that its approvals are signed with, and macOS asks you whether NookBar may use it: choose Always Allow, or those rules stop running until you allow it. An AppleScript rule also needs Automation for its app again: press Allow… on the rule in Settings › Rules.

## Uninstall

1. If you applied a spacing in Settings › Advanced, press Restore Apple's Spacing. If you turned on Open at login, turn it off in Settings › General.
2. Quit NookBar: right-click its icon and choose Quit NookBar. Every item it kept out of view comes back.
3. Move NookBar from Applications to the Trash.
4. Remove NookBar from System Settings › Privacy & Security › Accessibility and Screen Recording with −, or in Terminal:

   ```bash
   tccutil reset All com.lucasvu-labs.nookbar
   ```

5. To remove its data too, move `~/Library/Application Support/com.lucasvu-labs.nookbar` to the Trash and run `defaults delete com.lucasvu-labs.nookbar`. If you approved a shell or AppleScript rule, NookBar also keeps a key in your login keychain: delete the item `com.lucasvu-labs.nookbar` in Keychain Access, or run `security delete-generic-password -s com.lucasvu-labs.nookbar -a script-rule-approval-key`.

If you uninstalled NookBar with a spacing still applied, run `defaults -currentHost delete -globalDomain NSStatusItemSpacing` and `defaults -currentHost delete -globalDomain NSStatusItemSelectionPadding`, then log out and back in.

## Troubleshooting

- **macOS says NookBar is damaged or cannot be opened.** Download it again and [check it](#check-a-download) against `SHA256SUMS.txt`. If it matches, open it as in [step 3 of Install](#3-open-it-the-first-time).
- **System Settings shows Accessibility on, but NookBar says it is not allowed.** This happens after an update, since each build is signed ad hoc. Remove NookBar from the list with −, then press Allow… in NookBar and add it again: turning the switch off and on is not enough.
- **NookBar's icon is gone.** Open NookBar from Applications again: the copy that already runs opens its Settings. If you hid the icon with its shortcut, press the shortcut again.
- **An Intel Mac, or macOS 26.** NookBar has been tried only on Apple silicon Macs with macOS 27 so far. If something goes wrong there, [open an issue](https://github.com/lucasvu1302/nookbar/issues) and paste what Settings › About › Copy Diagnostics copies.

## For developers

NookBar is a native Swift app, AppKit and SwiftUI with no third-party dependency. With Xcode 27.1 on macOS 26.6 or later:

```bash
git clone https://github.com/lucasvu1302/nookbar.git
cd nookbar
make run
```

- [Developing NookBar](docs/development.md): what you need, every `make` command, signing local builds and how releases are made.
- [How NookBar behaves](docs/behavior.md): everything NookBar does, in detail.
- [Contributing](CONTRIBUTING.md): how to report a bug, suggest a feature or send a pull request, and the [Code of Conduct](CODE_OF_CONDUCT.md).
- [Architecture](docs/architecture.md) · [Decisions](DECISIONS.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md)

## License

NookBar's code and documentation are available under the [MIT License](LICENSE), © 2026 Lucasvu Labs.

The licence covers neither the NookBar name nor its artwork: the app icon in `NookBar/Assets.xcassets/AppIcon.appiconset/` and the icon and logo files in `docs/brand/` are © 2026 Lucasvu Labs, all rights reserved. A fork or a copy that you distribute needs a name and an icon of its own ([ADR-FURL-2026-11-30-002](decisions/ADR-FURL-2026-11-30-002-mit-licence-with-the-name-and-artwork-kept-out.md)).
