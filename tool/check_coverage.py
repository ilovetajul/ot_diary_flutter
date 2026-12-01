#!/usr/bin/env python3
"""Fail CI when overall or critical helper line coverage falls below its floor."""
from __future__ import annotations

import argparse
from pathlib import Path


CRITICAL_FILES = {
    "lib/utils/ot_cache_codec.dart": 90.0,
    "lib/utils/pending_sync_queue.dart": 90.0,
    "lib/utils/profile_restore_reconciler.dart": 90.0,
    "lib/utils/holiday_restore_reconciler.dart": 90.0,
    "lib/utils/profile_input_validator.dart": 90.0,
    "lib/utils/restore_summary.dart": 90.0,
    "lib/utils/local_queue_transaction_store.dart": 90.0,
    "lib/utils/ot_restore_reconciler.dart": 90.0,
}


def read_lcov(path: Path) -> dict[str, tuple[int, int]]:
    records: dict[str, list[int]] = {}
    current: str | None = None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("SF:"):
            current = line[3:]
            records[current] = [0, 0]
        elif current and line.startswith("LF:"):
            records[current][0] = int(line[3:])
        elif current and line.startswith("LH:"):
            records[current][1] = int(line[3:])
        elif line == "end_of_record":
            current = None
    return {name: (values[0], values[1]) for name, values in records.items()}


def find_record(records: dict[str, tuple[int, int]], suffix: str) -> tuple[int, int] | None:
    for name, counts in records.items():
        if name.replace("\\", "/").endswith(suffix):
            return counts
    return None


def percentage(hit: int, found: int) -> float:
    return 100.0 if found == 0 else 100.0 * hit / found


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("lcov", type=Path)
    parser.add_argument("--minimum-total", type=float, default=15.0)
    args = parser.parse_args()

    records = read_lcov(args.lcov)
    total_found = sum(found for found, _ in records.values())
    total_hit = sum(hit for _, hit in records.values())
    total = percentage(total_hit, total_found)
    print(f"Overall line coverage: {total_hit}/{total_found} ({total:.2f}%)")
    failures = []
    if total < args.minimum_total:
        failures.append(
            f"overall coverage {total:.2f}% is below the {args.minimum_total:.2f}% floor"
        )

    for path, minimum in CRITICAL_FILES.items():
        counts = find_record(records, path)
        if counts is None:
            failures.append(f"coverage record missing for {path}")
            continue
        found, hit = counts
        value = percentage(hit, found)
        print(f"{path}: {hit}/{found} ({value:.2f}%), minimum {minimum:.2f}%")
        if value < minimum:
            failures.append(f"{path} coverage {value:.2f}% is below {minimum:.2f}%")

    if failures:
        for failure in failures:
            print(f"ERROR: {failure}")
        return 1
    print("Coverage gates passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
