#!/usr/bin/env python3
"""`make ai-config-check`: the decision records pass as `agk run decision-log check --strict` would, wherever the
repo sits.

`decisions.external` in `.agent-kit/project.json` points at `../../lucasvu-labs/decisions` and `../../agent-kit/decisions`,
relative to the repo. A clone or a Claude Code worktree elsewhere cannot read them, so the decision log warns
REFERENCE_EXTERNAL_UNREADABLE there, and `--strict` would fail on that alone. This reads the check's JSON and fails on
every error and every other warning, as `--strict` does, and lists the references it could not check.

    agk run decision-log check --json | python3 -I scripts/check_decisions.py
"""

import json
import sys

UNREADABLE_EXTERNAL = "REFERENCE_EXTERNAL_UNREADABLE"


def main():
    report = json.load(sys.stdin)
    for check in report["checks"]:
        print(f"{check['status']:<7} {check['name']} — {check['detail']}")
    problems = []
    for finding in report["findings"]:
        if finding["code"] == UNREADABLE_EXTERNAL:
            print(f"not checked here: {finding['message']}")
        else:
            problems.append(f"{finding['severity'].upper()} {finding['code']}: {finding['message']}")
    for problem in problems:
        print(problem)
    if problems or not report["ok"]:
        print("decision-log: FAIL")
        return 1
    print("decision-log: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
