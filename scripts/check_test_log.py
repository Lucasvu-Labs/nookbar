#!/usr/bin/env python3
"""`make test-one` and `make package-test`: a SwiftPM log whose test run did not finish fails the target
(SPEC-FURL-2026-11-16-004).

SwiftPM exits 0 when --filter matches no test, and also when a test target's process ends early with exit 0, as one
did after a test closed a panel with performClose (SPEC-FURL-2026-11-16-001): the tests after it would pass without
running. Swift Testing prints "Test run started." when a target's run starts and "Test run with N tests ..." when it
ends, whether its tests passed or failed. Every SwiftPM run in the Makefile passes --no-parallel, and SwiftPM runs the
targets one after another, so a run is finished only when its summary comes before the next run starts or the log
ends. The symbol and any terminal colours before the text do not count. xcodebuild, and so make test, fails such a run
itself ("The test runner exited with code 0 before finishing running tests").

    python3 -I scripts/check_test_log.py <target> <swift test's exit> <log> [<filter>]

Prints one line per problem on stderr and exits 1 when the filter matched no test, when a run ended without its
summary, or when swift test exited 0 with no run and no warning. The recipes pass the log as /dev/fd/8, a file that
has no name any more. make test-log-check runs both recipes on saved logs: run it after changing this script.
"""

import re
import sys

COLOUR = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
# Swift Testing starts each line with a symbol (◇, ✔, ✘ or an SF Symbol) and a space; what follows them decides the
# line, so that a suite named "Test helpers" is no test.
PREFIX = r'^[^\w"]*'
RUN_STARTED = re.compile(PREFIX + r"Test run started\.$")
RUN_ENDED = re.compile(PREFIX + r"Test run with \d+ tests?\b")
# A test's start, as `Test "display name" started.` or `Test name() started.`; not a run's, nor a parameterized
# test's case (`Test case passing 1 argument ... started.`).
TEST_STARTED = re.compile(PREFIX + r"Test (?!run started\.$)(?!case passing )(.+) started\.$")
NO_MATCH = "No matching test cases were run"
NO_SUMMARY = '%s: a test run has no "Test run with" summary: its test process ended'


def problems(lines, target, status, test_filter):
    found = []
    no_match = any(NO_MATCH in line for line in lines)
    if test_filter is not None and no_match:
        found.append("%s: no test matches %s" % (target, test_filter))
    runs, running, last_test = 0, False, None
    for line in lines:
        if RUN_STARTED.search(line):
            if running:
                found.append(unfinished(target, last_test))
            runs, running, last_test = runs + 1, True, None
        elif RUN_ENDED.search(line):
            running = False
        elif running:
            match = TEST_STARTED.search(line)
            if match:
                last_test = match.group(1)
    if running:
        found.append(unfinished(target, last_test))
    if runs == 0 and not no_match and status == 0:
        found.append("%s: no test run started, though swift test exited 0" % target)
    return found


def unfinished(target, last_test):
    if last_test is None:
        return (NO_SUMMARY + " before any test started") % target
    return (NO_SUMMARY + " after test %s started, and the tests after it did not run") % (target, last_test)


def main(argv):
    if len(argv) not in (4, 5) or not argv[2].isdigit():
        print("usage: python3 -I scripts/check_test_log.py <target> <swift test's exit> <log> [<filter>]",
              file=sys.stderr)
        return 2
    target, status, path = argv[1], int(argv[2]), argv[3]
    test_filter = argv[4] if len(argv) == 5 else None
    with open(path, encoding="utf-8", errors="replace") as log:
        # /dev/fd/8 shares its read position with every other opener of it, such as the warnings check.
        log.seek(0)
        lines = [COLOUR.sub("", line.rstrip("\r\n")) for line in log]
    found = problems(lines, target, status, test_filter)
    for problem in found:
        print(problem, file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
