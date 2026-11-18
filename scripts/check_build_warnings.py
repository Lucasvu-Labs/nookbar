#!/usr/bin/env python3
"""`make build`, `make test`, `make release`, `make test-one` and `make package-test`: a Swift warning in this
checkout's sources fails the target (SPEC-FURL-2026-11-18-009).

Warnings are errors here (ADR-FURL-2026-11-13-002), but `.treatAllWarnings(as: .error)` and
SWIFT_TREAT_WARNINGS_AS_ERRORS let some through: on 2026-11-18 two #ActorIsolatedCall warnings in
RuleEnvironmentSources.swift passed both, and the build passed (d1ebe24). The compiler prints such a warning at the
start of a line as `<file>.swift:<line>:<column>: warning: <message>`. It counts when the file, its symbolic links
resolved, is in this checkout and outside its build output (build/ and any .build or DerivedData folder). No other line
counts, such as SwiftPM's "warning: No matching test cases were run", Xcode's appintentsmetadataprocessor "warning:
Metadata extraction skipped, no AppIntents.framework dependency found", or the excerpt lines under a diagnostic.

    python3 -I scripts/check_build_warnings.py <target> <checkout> <log>

Prints one line per distinct warning on stderr, in the order the log shows them, and exits 1 when there is one. The
recipes pass the log as /dev/fd/8, which another check may already have read to its end, so it is read from its start.
make test-log-check runs the five recipes on saved logs: run it after changing this script.
"""

import os
import re
import sys

COLOUR = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
WARNING = re.compile(r"^\s*(?P<file>[^:\s][^:]*\.swift):(?P<line>\d+):(?P<column>\d+): warning: (?P<message>.*)$")
BUILD_OUTPUT = {".build", "DerivedData"}


def in_checkout(file, checkout):
    """The file's path relative to the checkout, or None when it is outside it or in its build output."""
    relative = os.path.relpath(os.path.realpath(file), checkout)
    parts = relative.split(os.sep)
    if parts[0] in (os.pardir, "build") or BUILD_OUTPUT.intersection(parts):
        return None
    return relative


def warnings(lines, checkout):
    found = []
    for line in lines:
        match = WARNING.match(line)
        if not match:
            continue
        relative = in_checkout(match.group("file"), checkout)
        if relative is None:
            continue
        warning = "%s:%s:%s: %s" % (relative, match.group("line"), match.group("column"), match.group("message"))
        if warning not in found:
            found.append(warning)
    return found


def main(argv):
    if len(argv) != 4:
        print("usage: python3 -I scripts/check_build_warnings.py <target> <checkout> <log>", file=sys.stderr)
        return 2
    target, checkout, path = argv[1], os.path.realpath(argv[2]), argv[3]
    with open(path, encoding="utf-8", errors="replace") as log:
        log.seek(0)
        lines = [COLOUR.sub("", line.rstrip("\r\n")) for line in log]
    found = warnings(lines, checkout)
    for warning in found:
        print("%s: Swift warning in this checkout: %s" % (target, warning), file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
