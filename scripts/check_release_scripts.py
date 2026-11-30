#!/usr/bin/env python3
"""make release-scripts-check: NookBar's release scripts, checked without building or calling GitHub
(SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-30-001).

  notes     scripts/release_notes.py on a CHANGELOG of its own and on the repository's: a new release's notes, an
            unknown version, the Download section put on top of notes without one and in place of an old one, byte for
            byte, and the sentence on macOS 26 for versions before 0.3.0;
  publish   scripts/publish-release.sh with a stand-in for gh that notes each call: a new release (Latest only for the
            highest tag), a published one, a draft left by a failed run, a wrong tag, a missing, extra or changed file,
            a CHANGELOG without the version, and GitHub failing to read the release;
  workflow  .github/workflows/release.yml: read-only permissions but for its job, the tag checked first and passed to
            the shell only through the environment, actions pinned by SHA, and no checkout that keeps credentials;
  readme    README.md: the Install table names the files scripts/package-release.sh makes, the Macs NookBar was tried
            on, no sentence that calls a build notarized, and the user guide's sections in order; docs/development.md
            keeps the development sections and docs/behavior.md the behaviour text; every relative link and picture
            in the three files points at a file that exists.

Each check prints "ok" or "not ok" with its name, and the run ends with the counts. It exits 1 when a check failed and
2 on an unknown case. Names pick cases, all four by default:
  python3 -I scripts/check_release_scripts.py [notes] [publish] [workflow] [readme]
"""

from __future__ import annotations

import hashlib
import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NOTES = ROOT / "scripts" / "release_notes.py"
PUBLISH = ROOT / "scripts" / "publish-release.sh"
PACKAGE = ROOT / "scripts" / "package-release.sh"
WORKFLOW = ROOT / ".github" / "workflows" / "release.yml"
README = ROOT / "README.md"
DEVELOPMENT = ROOT / "docs" / "development.md"
BEHAVIOR = ROOT / "docs" / "behavior.md"
CHANGELOG = ROOT / "CHANGELOG.md"
START = "<!-- nookbar-download:start -->"
END = "<!-- nookbar-download:end -->"
REPO = "owner/name"
ARCHS = ("arm64", "x86_64", "universal")
TRIED = "tried only on Apple silicon Macs with macOS 27"

SECTION_040 = "Summary for 0.4.0.\n\n### Added\n\n- A thing.\n"
SECTION_020 = "Summary for 0.2.0.\n\n### Fixed\n\n- Another thing.\n"
FIXTURE_CHANGELOG = (
    "# Changelog\n\nIntro.\n\n## [Unreleased]\n\n## [0.4.0] - 2026-12-01\n\n"
    + SECTION_040
    + "\n## [0.2.0] - 2026-11-23\n\n"
    + SECTION_020
    + "\n"
)

# The stand-in for gh: it notes each call as one line, its arguments joined by the unit separator, and answers from
# the FAKE_* environment: the tags, and a release that is missing, published, a draft, or unreadable.
STAND_IN = r"""#!/bin/bash
set -u
(IFS=$'\x1f'; printf '%s\n' "$*") >>"$FAKE_DIR/calls"
if [[ "${1:-}" == api ]]; then
  for tag in $FAKE_TAGS; do echo "$tag"; done
  exit 0
fi
if [[ "${1:-}" == release ]]; then
  case "${2:-}" in
    view)
      case "$FAKE_RELEASE" in
        none) echo "release not found" >&2; exit 1 ;;
        error) echo "HTTP 502: Bad Gateway" >&2; exit 1 ;;
        *) exec python3 -I -c '
import json, sys
body = open(sys.argv[2], encoding="utf-8", newline="").read()
print(json.dumps({"isDraft": sys.argv[1] == "draft", "body": body}))
' "$FAKE_RELEASE" "$FAKE_BODY" ;;
      esac ;;
    create | edit)
      previous=""
      for argument in "$@"; do
        if [[ "$previous" == --notes-file ]]; then cp "$argument" "$FAKE_DIR/$2-notes.md"; fi
        previous="$argument"
      done
      exit 0 ;;
    upload) exit 0 ;;
  esac
fi
echo "stand-in gh: unexpected call" >&2
exit 1
"""

results: list[bool] = []


def check(name: str, passed: bool, detail: str = "") -> None:
    results.append(passed)
    suffix = f": {detail}" if detail and not passed else ""
    print(f"{'ok' if passed else 'not ok'} {len(results)} - {name}{suffix}")


def run(args: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(args, capture_output=True, env=env, check=False)


def notes(*args: str) -> subprocess.CompletedProcess[bytes]:
    return run([sys.executable, "-I", str(NOTES), *args])


def tail(output: bytes) -> str:
    return output.decode(errors="replace")[-300:]


def case_notes(tmp: Path) -> None:
    changelog = tmp / "CHANGELOG.md"
    changelog.write_text(FIXTURE_CHANGELOG, encoding="utf-8")

    new = notes("new", "--version", "0.4.0", "--repo", REPO, "--changelog", str(changelog))
    out = new.stdout.decode("utf-8", "surrogateescape")
    block, _, rest = out.partition(END + "\n")
    check(
        "notes: a new release's notes start with the Download section",
        new.returncode == 0 and out.startswith(START + "\n") and bool(rest),
        f"exit {new.returncode}: {tail(new.stderr)}",
    )
    check(
        "notes: the CHANGELOG section follows it as it is, without its heading",
        rest == "\n" + SECTION_040,
        repr(rest[:120]),
    )
    links = [
        f"https://github.com/{REPO}/releases/download/v0.4.0/NookBar_0.4.0_{arch}.{kind}"
        for arch in ARCHS
        for kind in ("dmg", "zip")
    ]
    check("notes: the table links the six files of the tag", all(f"]({link})" in block for link in links))
    check(
        "notes: the section names macOS 26 or later and the Macs NookBar was tried on",
        "needs macOS 26 or later" in block and TRIED in block,
    )
    check(
        "notes: 0.4.0 has no sentence about macOS 26 support coming in 0.3.0",
        new.returncode == 0 and "came in 0.3.0" not in block,
    )
    check(
        "notes: the section explains the first open, the checksums and where to read more",
        "Open Anyway" in block
        and "xattr -dr com.apple.quarantine" in block
        and "shasum -a 256 -c SHA256SUMS.txt" in block
        and f"https://github.com/{REPO}#install" in block,
    )

    older = notes("new", "--version", "0.2.0", "--repo", REPO, "--changelog", str(changelog))
    older_block, _, older_rest = older.stdout.decode().partition(END + "\n")
    check(
        "notes: the last section of a CHANGELOG ends the notes",
        older.returncode == 0 and older_rest == "\n" + SECTION_020,
        repr(older_rest[:120]),
    )
    check(
        "notes: a version before 0.3.0 says macOS 26 support came in 0.3.0",
        "came in 0.3.0" in older_block and TRIED in older_block,
    )

    missing = notes("new", "--version", "9.9.9", "--repo", REPO, "--changelog", str(changelog))
    check(
        "notes: a version the CHANGELOG lacks exits 1 and prints nothing",
        missing.returncode == 1 and missing.stdout == b"",
        f"exit {missing.returncode}",
    )
    wrong = [
        notes("new", "--version", "0.3", "--repo", REPO, "--changelog", str(changelog)),
        notes("new", "--version", "0.4.0", "--repo", "owner", "--changelog", str(changelog)),
    ]
    check(
        "notes: a wrong version or repository exits 2 with its usage",
        all(w.returncode == 2 and w.stdout == b"" and b"usage:" in w.stderr for w in wrong),
        str([w.returncode for w in wrong]),
    )

    section = (block + END + "\n").encode()
    plain = b"Summary line.\r\n\r\n### Fixed\r\n\r\n- A fix."
    (tmp / "plain.md").write_bytes(plain)
    merged = notes("merge", "--version", "0.4.0", "--repo", REPO, "--body", str(tmp / "plain.md"))
    check(
        "notes: merge puts the section on top of notes without one and keeps every byte after it",
        merged.returncode == 0 and merged.stdout == section + b"\n" + plain,
        repr(merged.stdout[-80:]),
    )
    before = b"Intro kept.\r\n"
    after = b"\r\nSummary line.\r\n\r\n- Item."
    stale = before + START.encode() + b"\r\n## Download\r\n\r\nOld text.\r\n" + END.encode() + b"\r\n" + after
    (tmp / "stale.md").write_bytes(stale)
    replaced = notes("merge", "--version", "0.4.0", "--repo", REPO, "--body", str(tmp / "stale.md"))
    check(
        "notes: merge replaces an old section and keeps every byte around it",
        replaced.returncode == 0 and replaced.stdout == before + section + after,
        repr(replaced.stdout[:80]),
    )
    check(
        "notes: merged notes hold one section",
        replaced.stdout.count(START.encode()) == 1 and replaced.stdout.count(END.encode()) == 1,
    )
    (tmp / "twice.md").write_bytes(stale + b"\n" + START.encode() + b"\n")
    broken = notes("merge", "--version", "0.4.0", "--repo", REPO, "--body", str(tmp / "twice.md"))
    check(
        "notes: notes with a second start marker exit 1 and print nothing",
        broken.returncode == 1 and broken.stdout == b"",
        f"exit {broken.returncode}",
    )

    text = CHANGELOG.read_text(encoding="utf-8")
    match = re.search(r"^## \[0\.3\.0\][^\n]*\n(.*?)(?=^## \[)", text, re.S | re.M)
    expected = match.group(1).strip("\n") + "\n" if match else None
    real = notes("new", "--version", "0.3.0", "--repo", REPO, "--changelog", str(CHANGELOG))
    real_block, _, real_rest = real.stdout.decode().partition(END + "\n")
    check(
        "notes: 0.3.0 from the repository's CHANGELOG runs from its summary to before 0.2.0",
        expected is not None and real.returncode == 0 and real_rest == "\n" + expected,
    )
    check(
        "notes: 0.3.0, which brought macOS 26 support, has no sentence about it coming in 0.3.0",
        real.returncode == 0 and TRIED in real_block and "came in 0.3.0" not in real_block,
    )


def kind(call: list[str]) -> str:
    return "api" if call[:1] == ["api"] else " ".join(call[:2])


def value(call: list[str], flag: str) -> str | None:
    return call[call.index(flag) + 1] if flag in call[:-1] else None


def make_dist(folder: Path, version: str) -> None:
    folder.mkdir()
    sums = []
    for arch in ARCHS:
        for suffix in ("dmg", "zip"):
            name = f"NookBar_{version}_{arch}.{suffix}"
            data = f"{name} stand-in\n".encode()
            (folder / name).write_bytes(data)
            sums.append(f"{hashlib.sha256(data).hexdigest()}  {name}\n")
    (folder / "SHA256SUMS.txt").write_text("".join(sums), encoding="utf-8")


def publish(
    tmp: Path,
    name: str,
    tag: str,
    release: str,
    tags: str,
    dist_version: str | None = None,
    body: bytes = b"Old notes.\n",
    mutate: Callable[[Path], None] | None = None,
) -> tuple[subprocess.CompletedProcess[bytes], list[list[str]], Path]:
    work = tmp / name
    work.mkdir()
    gh = work / "gh"
    gh.write_text(STAND_IN, encoding="utf-8")
    gh.chmod(0o755)
    dist = work / "dist"
    make_dist(dist, dist_version or tag.removeprefix("v"))
    if mutate:
        mutate(dist)
    (work / "CHANGELOG.md").write_text(FIXTURE_CHANGELOG, encoding="utf-8")
    (work / "body.md").write_bytes(body)
    env = dict(
        os.environ,
        GH=str(gh),
        FAKE_DIR=str(work),
        FAKE_RELEASE=release,
        FAKE_TAGS=tags,
        FAKE_BODY=str(work / "body.md"),
    )
    command = [str(PUBLISH), "--tag", tag, "--dir", str(dist), "--changelog", str(work / "CHANGELOG.md")]
    proc = run([*command, "--repo", REPO], env=env)
    calls_file = work / "calls"
    lines = calls_file.read_text(encoding="utf-8").splitlines() if calls_file.exists() else []
    return proc, [line.split("\x1f") for line in lines], work


def uploaded(call: list[str], work: Path) -> list[str]:
    folder = str(work / "dist") + "/"
    return sorted(Path(argument).name for argument in call if argument.startswith(folder))


def files(version: str) -> list[str]:
    names = [f"NookBar_{version}_{arch}.{suffix}" for arch in ARCHS for suffix in ("dmg", "zip")]
    return sorted(names + ["SHA256SUMS.txt"])


def case_publish(tmp: Path) -> None:
    if not os.access(PUBLISH, os.X_OK):
        check("publish: scripts/publish-release.sh exists and is executable", False)
        return

    proc, calls, work = publish(tmp, "new-highest", "v0.4.0", "none", "v0.1.0 v0.2.0 v0.4.0 v0.4.0-beta nightly")
    kinds = [kind(call) for call in calls]
    check(
        "publish: a new release is made as a draft, gets its files, then is published",
        proc.returncode == 0 and kinds == ["api", "release view", "release create", "release upload", "release edit"],
        f"exit {proc.returncode} {kinds}: {tail(proc.stderr)}",
    )
    create = calls[2] if len(calls) > 2 else []
    check(
        "publish: the draft is named NookBar 0.4.0 and needs the tag to exist",
        "--draft" in create and "--verify-tag" in create and value(create, "--title") == "NookBar 0.4.0",
    )
    expected = notes("new", "--version", "0.4.0", "--repo", REPO, "--changelog", str(work / "CHANGELOG.md")).stdout
    written = work / "create-notes.md"
    check(
        "publish: the new release's notes are those of release_notes.py",
        written.exists() and written.read_bytes() == expected,
    )
    upload = calls[3] if len(calls) > 3 else []
    check(
        "publish: the upload carries the seven files and replaces nothing",
        uploaded(upload, work) == files("0.4.0") and "--clobber" not in upload,
    )
    edit = calls[4] if len(calls) > 4 else []
    check("publish: the highest tag is published as Latest", "--draft=false" in edit and "--latest=true" in edit)

    proc, calls, work = publish(tmp, "new-older", "v0.2.0", "none", "v0.1.0 v0.2.0 v0.3.0")
    edit = calls[-1] if calls else []
    check(
        "publish: an older tag's new release is published but never Latest",
        proc.returncode == 0 and kind(edit) == "release edit" and "--draft=false" in edit and "--latest=false" in edit,
        f"exit {proc.returncode} {[kind(call) for call in calls]}",
    )

    old_body = b"Old summary.\r\n\r\n### Fixed\r\n\r\n- Kept."
    proc, calls, work = publish(tmp, "published", "v0.3.0", "published", "v0.1.0 v0.2.0 v0.3.0", body=old_body)
    kinds = [kind(call) for call in calls]
    check(
        "publish: a published release gets its files and its notes the section",
        proc.returncode == 0 and kinds == ["api", "release view", "release upload", "release edit"],
        f"exit {proc.returncode} {kinds}: {tail(proc.stderr)}",
    )
    upload = calls[2] if len(calls) > 2 else []
    check(
        "publish: the files replace those of the same name",
        "--clobber" in upload and uploaded(upload, work) == files("0.3.0"),
    )
    edited = (work / "edit-notes.md").read_bytes() if (work / "edit-notes.md").exists() else b""
    check(
        "publish: the old notes stay whole under the section",
        edited.endswith(b"\n" + old_body) and edited.count(START.encode()) == 1,
    )
    check(
        "publish: a published release keeps its Latest flag and stays published",
        bool(calls) and all(not any(a.startswith(("--latest", "--draft")) for a in call) for call in calls),
    )

    proc, calls, work = publish(tmp, "draft", "v0.3.0", "draft", "v0.1.0 v0.2.0 v0.3.0")
    kinds = [kind(call) for call in calls]
    check(
        "publish: a draft left by a failed run gets its files and section, then is published as Latest",
        proc.returncode == 0
        and kinds == ["api", "release view", "release upload", "release edit", "release edit"]
        and "--draft=false" in calls[-1]
        and "--latest=true" in calls[-1],
        f"exit {proc.returncode} {kinds}",
    )

    for index, tag in enumerate(("v0.3.0;rm -rf ~", "0.3.0", "v0.3")):
        proc, calls, work = publish(tmp, f"bad-tag-{index}", tag, "none", "v0.3.0", dist_version="0.3.0")
        check(
            f"publish: the tag {tag!r} exits 2 before any call",
            proc.returncode == 2 and calls == [],
            f"exit {proc.returncode}, {len(calls)} calls",
        )

    def drop(folder: Path) -> None:
        (folder / "NookBar_0.4.0_x86_64.zip").unlink()

    def extra(folder: Path) -> None:
        (folder / "notes.txt").write_text("extra", encoding="utf-8")

    def change(folder: Path) -> None:
        (folder / "NookBar_0.4.0_arm64.dmg").write_bytes(b"changed")

    for label, mutate in (("a missing file", drop), ("an extra file", extra), ("a changed file", change)):
        proc, calls, work = publish(tmp, "dist-" + label.split()[1], "v0.4.0", "none", "v0.4.0", mutate=mutate)
        check(
            f"publish: {label} in the folder stops it before any call",
            proc.returncode != 0 and calls == [],
            f"exit {proc.returncode}, {len(calls)} calls",
        )

    proc, calls, work = publish(tmp, "view-error", "v0.4.0", "error", "v0.4.0")
    kinds = [kind(call) for call in calls]
    check(
        "publish: an error reading the release stops it before any write",
        proc.returncode != 0 and kinds == ["api", "release view"],
        f"exit {proc.returncode} {kinds}",
    )

    proc, calls, work = publish(tmp, "no-section", "v0.5.0", "none", "v0.5.0")
    kinds = [kind(call) for call in calls]
    check(
        "publish: a CHANGELOG without the version stops it before any write",
        proc.returncode != 0 and kinds == ["api", "release view"],
        f"exit {proc.returncode} {kinds}",
    )


def run_block_lines(lines: list[str]) -> list[str]:
    """The lines of every run: key, a block's lines or a one-line command."""
    found = []
    index = 0
    while index < len(lines):
        match = re.match(r"^(\s*)(- )?run:\s*(.*)$", lines[index])
        if not match:
            index += 1
            continue
        column = len(match.group(1)) + (2 if match.group(2) else 0)
        if match.group(3) in ("|", ">", "|-", ">-"):
            index += 1
            while index < len(lines):
                line = lines[index]
                if line.strip() and len(line) - len(line.lstrip()) <= column:
                    break
                found.append(line)
                index += 1
            continue
        found.append(lines[index])
        index += 1
    return found


def case_workflow(tmp: Path) -> None:
    if not WORKFLOW.exists():
        check("workflow: .github/workflows/release.yml exists", False)
        return
    text = WORKFLOW.read_text(encoding="utf-8")
    top = re.search(r"^permissions:\n((?:[ \t]+.*\n)+)", text, re.M)
    check("workflow: the default permissions are contents: read", bool(top) and top.group(1).strip() == "contents: read")
    job = re.search(r"^  release:\n((?:    .*\n|\n)+)", text, re.M)
    check(
        "workflow: only the release job may write the repository's contents",
        text.count("contents: write") == 1
        and bool(job)
        and "    permissions:\n      contents: write\n" in job.group(1),
    )
    check(
        "workflow: it runs for pushed vX.Y.Z tags and for a tag given by hand",
        re.search(r"^  push:\n    tags: \[.v\*\.\*\.\*.\]\n", text, re.M) is not None
        and re.search(r"^  workflow_dispatch:\n    inputs:\n      tag:\n", text, re.M) is not None,
    )
    uses = re.findall(r"^\s*(?:- )?uses:\s*(\S+)", text, re.M)
    check(
        "workflow: every action is pinned to a commit SHA",
        bool(uses) and all(re.fullmatch(r"[\w.-]+/[\w.-]+@[0-9a-f]{40}", u) for u in uses),
        str(uses),
    )
    checkouts = sum(1 for u in uses if u.startswith("actions/checkout@"))
    check("workflow: no checkout keeps credentials", checkouts > 0 and text.count("persist-credentials: false") == checkouts)
    lines = run_block_lines(text.splitlines())
    offenders = [line.strip() for line in lines if "${{" in line]
    check("workflow: no run block holds a ${{ }} expression", bool(lines) and not offenders, str(offenders[:3]))
    steps = re.search(r"^    steps:\n(.*)", text, re.M | re.S)
    first = re.split(r"^      - ", steps.group(1), flags=re.M)[1] if steps else ""
    check(
        "workflow: the first step checks the tag before anything else",
        'if [[ ! "$TAG" =~ ^v[0-9]+\\.[0-9]+\\.[0-9]+$ ]]; then' in first and "exit 1" in first and "uses:" not in first,
    )
    check(
        "workflow: the tag reaches the shell only as $TAG",
        "TAG: ${{ inputs.tag || github.ref_name }}" in text and "inputs.tag" not in "\n".join(lines),
    )


def case_readme(tmp: Path) -> None:
    text = README.read_text(encoding="utf-8")
    package = PACKAGE.read_text(encoding="utf-8") if PACKAGE.exists() else ""
    check(
        "readme: scripts/package-release.sh names its files NookBar_<version>_<arch> for arm64, x86_64 and universal",
        "NookBar_${version}_${arch}" in package and re.search(r"\barm64 x86_64 universal\b", package) is not None,
    )
    table = [line for line in text.splitlines() if line.startswith("| ")]
    for mac, name in (("Apple silicon", "arm64"), ("Intel", "x86_64"), ("universal", "universal")):
        wanted = f"`NookBar_<version>_{name}.dmg`"
        check(f"readme: the Install table gives {mac} Macs {wanted}", any(mac in line and wanted in line for line in table))
    claims = [
        match.start()
        for match in re.finditer(r"notari[sz]ed", text, re.I)
        if text[max(0, match.start() - 4) : match.start()].lower() != "not "
    ]
    check(
        "readme: no sentence calls a build notarized",
        not claims,
        str([text[max(0, i - 40) : i + 12] for i in claims[:2]]),
    )
    check("readme: it says which Macs NookBar was tried on", TRIED in text)
    user_guide = [
        "## Features",
        "## Install",
        "## Quick start",
        "## Update",
        "## Uninstall",
        "## Troubleshooting",
        "## For developers",
        "## License",
    ]
    in_order(text, user_guide, "readme: README.md is the user guide, its sections in order")
    development = DEVELOPMENT.read_text(encoding="utf-8") if DEVELOPMENT.exists() else ""
    sections = ["## Data", "## Permissions", "## Languages", "## Signing local builds", "## Commands", "## Releasing", "## Layout"]
    in_order(development, sections, "readme: docs/development.md keeps the development sections in order")
    behavior = BEHAVIOR.read_text(encoding="utf-8") if BEHAVIOR.exists() else ""
    check("readme: docs/behavior.md keeps the description of what NookBar does", "Left of its icon it keeps two zones" in behavior)
    broken = [f"{path.name}: {target}" for path in (README, DEVELOPMENT, BEHAVIOR) for target in broken_links(path)]
    check("readme: every relative link and picture in the three files points at a file that exists", not broken, str(broken[:5]))


def in_order(text: str, headings: list[str], name: str) -> None:
    places = [re.search(rf"^{re.escape(heading)}$", text, re.M) for heading in headings]
    missing = [heading for heading, place in zip(headings, places) if place is None]
    ordered = not missing and all(a.start() < b.start() for a, b in zip(places, places[1:]))
    check(name, ordered, f"missing or out of order: {missing}")


def broken_links(path: Path) -> list[str]:
    """The relative targets of Markdown links, images and HTML src, srcset and href in path that name no file."""
    if not path.exists():
        return ["(the file itself)"]
    text = path.read_text(encoding="utf-8")
    targets = re.findall(r"\]\(([^)\s]+)\)", text) + re.findall(r'(?:src|srcset|href)="([^"]+)"', text)
    broken = []
    for target in targets:
        if re.match(r"(https?:|mailto:|#)", target):
            continue
        if not (path.parent / target.split("#", 1)[0]).exists():
            broken.append(target)
    return broken


CASES: dict[str, Callable[[Path], None]] = {
    "notes": case_notes,
    "publish": case_publish,
    "workflow": case_workflow,
    "readme": case_readme,
}


def main(argv: list[str]) -> int:
    names = argv or list(CASES)
    unknown = [name for name in names if name not in CASES]
    if unknown:
        print(f"release-scripts-check: unknown case {' '.join(unknown)}; pick from {' '.join(CASES)}", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="nookbar-release-check.") as tmp:
        for name in names:
            folder = Path(tmp) / name
            folder.mkdir()
            try:
                CASES[name](folder)
            except Exception as error:  # a case that breaks counts as failed, with what broke it
                check(f"{name}: runs to its end", False, repr(error))
    failed = results.count(False)
    print(f"release-scripts-check: {len(results) - failed} passed, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
