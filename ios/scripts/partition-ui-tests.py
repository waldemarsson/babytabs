#!/usr/bin/env python3
"""Prints one CI shard of the UI tests, for `xcodebuild -only-testing @<file>`.

Usage: partition-ui-tests.py <enumeration.json> <shard> <total>

<enumeration.json> is the output of `xcodebuild test-without-building -enumerate-tests
-test-enumeration-style flat -test-enumeration-format json`, so a new UI test lands in a shard
without editing CI. Tests are sorted and dealt round-robin, so every shard is stable across runs
and every enabled test is in exactly one. Exits non-zero when a shard would be empty: a shard
that runs nothing must not pass.
"""
import json
import sys


def partition(identifiers, shard, total):
    return sorted(identifiers)[shard - 1::total]


def main(argv):
    if len(argv) != 3:
        sys.exit(__doc__)
    path, shard, total = argv[0], int(argv[1]), int(argv[2])
    if not 1 <= shard <= total:
        sys.exit(f"shard {shard} is not in 1...{total}")
    with open(path) as f:
        data = json.load(f)
    # Target/Class/test(): a class listed on its own (a shared base class) has no test to run.
    identifiers = {
        t["identifier"] for plan in data["values"] for t in plan["enabledTests"]
        if t["identifier"].count("/") >= 2
    }
    if not identifiers:
        sys.exit(f"no tests enumerated in {path}")
    tests = partition(identifiers, shard, total)
    if not tests:
        sys.exit(f"shard {shard} of {total} is empty ({len(identifiers)} tests)")
    print("\n".join(tests))


if __name__ == "__main__":
    main(sys.argv[1:])
