#!/usr/bin/env python3
"""Release notes for NookBar's GitHub releases (SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-30-001).

The notes open with a Download section between two marker lines, which the Release workflow writes for every tag
through scripts/publish-release.sh:

  python3 -I scripts/release_notes.py new --version X.Y.Z --repo owner/name --changelog CHANGELOG.md
      prints the Download section, a blank line, then the CHANGELOG section `## [X.Y.Z]` as it is, from its first line
      after the heading to its last line before the next section, without the blank lines around it;
  python3 -I scripts/release_notes.py merge --version X.Y.Z --repo owner/name --body notes.md
      prints notes.md with its Download section replaced, or with one put on top, then a blank line, when it has none.
      Every other byte stays as it was, CRLF line ends and a missing last line end included.

It exits 2 on a wrong argument. It exits 1, printing nothing, when the CHANGELOG has no section for the version, or when
the notes do not hold each marker, alone on its line, either never or once with the start before the end.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

START = "<!-- nookbar-download:start -->"
END = "<!-- nookbar-download:end -->"
VERSION = re.compile(r"(\d+)\.(\d+)\.(\d+)")
REPO = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")
# The rows of the table: the Mac, then the architecture in the files' names, as scripts/package-release.sh names them.
MACS = (("Apple silicon (M1 or later)", "arm64"), ("Intel", "x86_64"), ("Either (universal)", "universal"))
# NookBar reads macOS 26's menu bar from 0.3.0 on (CHANGELOG 0.3.0), so the notes of an earlier version say so.
MACOS_26_SUPPORT = (0, 3, 0)


def download_section(version: str, repo: str) -> str:
    base = f"https://github.com/{repo}/releases/download/v{version}"
    rows = "".join(
        f"| {mac} | [NookBar_{version}_{arch}.dmg]({base}/NookBar_{version}_{arch}.dmg) "
        f"| [NookBar_{version}_{arch}.zip]({base}/NookBar_{version}_{arch}.zip) |\n"
        for mac, arch in MACS
    )
    tried = "NookBar has been tried only on Apple silicon Macs with macOS 27 so far."
    numbers = VERSION.fullmatch(version)
    if numbers and tuple(int(part) for part in numbers.groups()) < MACOS_26_SUPPORT:
        tried += " Support for macOS 26 came in 0.3.0, so on macOS 26 use 0.3.0 or later."
    return (
        f"{START}\n"
        "## Download\n"
        "\n"
        f"NookBar {version} needs macOS 26 or later. "
        "Pick the file for your Mac's chip, which Apple menu › About This Mac shows:\n"
        "\n"
        "| Your Mac | Disk image | Zip |\n"
        "| --- | --- | --- |\n"
        f"{rows}"
        "\n"
        f"{tried}\n"
        "\n"
        "Open the disk image and drag NookBar into Applications. These builds are signed ad hoc and not notarized, so "
        "macOS blocks NookBar the first time you open it: choose Done, then click Open Anyway in System Settings › "
        "Privacy & Security, or run `xattr -dr com.apple.quarantine /Applications/NookBar.app` once.\n"
        "\n"
        "To check a download, run `shasum -a 256 -c SHA256SUMS.txt --ignore-missing` in the folder that holds it. "
        f"Installing, permissions, updates and uninstalling: [README › Install](https://github.com/{repo}#install). "
        f"The newest version is always at [Releases › Latest](https://github.com/{repo}/releases/latest).\n"
        f"{END}\n"
    )


def changelog_section(changelog: str, version: str) -> str | None:
    """The section `## [version]` without its heading and the blank lines around it, or None when there is none."""
    heading = f"## [{version}]"
    lines = changelog.splitlines(keepends=True)
    first = None
    last = len(lines)
    for index, line in enumerate(lines):
        if not line.startswith("## ["):
            continue
        if first is not None:
            last = index
            break
        if line.startswith(heading) and line[len(heading) : len(heading) + 1] in ("", " ", "\r", "\n"):
            first = index + 1
    if first is None:
        return None
    body = lines[first:last]
    while body and not body[0].strip():
        body.pop(0)
    while body and not body[-1].strip():
        body.pop()
    if not body:
        return None
    text = "".join(body)
    return text if text.endswith("\n") else text + "\n"


def merged(body: str, section: str) -> str | None:
    """The notes with the section in place of their own, or on top of them; None when the markers do not pair up."""
    lines = body.splitlines(keepends=True)
    starts = [index for index, line in enumerate(lines) if line.rstrip("\r\n") == START]
    ends = [index for index, line in enumerate(lines) if line.rstrip("\r\n") == END]
    if not starts and not ends:
        return section + "\n" + body
    if len(starts) == 1 and len(ends) == 1 and starts[0] < ends[0]:
        return "".join(lines[: starts[0]]) + section + "".join(lines[ends[0] + 1 :])
    return None


def read(path: str) -> str:
    # surrogateescape keeps any byte that is not UTF-8 as it was.
    return Path(path).read_bytes().decode("utf-8", "surrogateescape")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="scripts/release_notes.py", description="Release notes for NookBar's GitHub releases."
    )
    commands = parser.add_subparsers(dest="command", required=True)
    for name, source in (("new", "--changelog"), ("merge", "--body")):
        command = commands.add_parser(name)
        command.add_argument("--version", required=True)
        command.add_argument("--repo", required=True)
        command.add_argument(source, required=True, dest="source")
    options = parser.parse_args(argv)
    if not VERSION.fullmatch(options.version):
        parser.error("--version must look like 0.3.0")
    if not REPO.fullmatch(options.repo):
        parser.error("--repo must look like owner/name")

    section = download_section(options.version, options.repo)
    if options.command == "new":
        release = changelog_section(read(options.source), options.version)
        if release is None:
            print(f"release_notes: {options.source} has no section for {options.version}", file=sys.stderr)
            return 1
        notes = section + "\n" + release
    else:
        notes = merged(read(options.source), section)
        if notes is None:
            print(
                f"release_notes: {options.source} must hold {START} and {END} once each, in that order, or neither",
                file=sys.stderr,
            )
            return 1
    sys.stdout.buffer.write(notes.encode("utf-8", "surrogateescape"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
