#!/usr/bin/env python3
"""Python tests for the authoritative test inventory (P0-07).

Validates that `tests/inventory.json` / `tests/INVENTORY.md`:

- are current (regenerating reproduces the checked-in bytes),
- count every discoverable unit test, compile-fail fixture, crash-expected
  fixture, template, and golden example — no test escapes the inventory,
- separate the coverage gates (API-surface) from the behavioral checks,
- reconcile the historical 54/55 discrepancy.

Run from the project root:
    python3 -m unittest discover -s tests/python -p "test_*.py"
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
INVENTORY = ROOT / "tests" / "inventory.json"
REPORT = ROOT / "tests" / "INVENTORY.md"
GEN = ROOT / "scripts" / "test_inventory.py"

DATA = json.loads(INVENTORY.read_text(encoding="utf-8")) if INVENTORY.exists() else {}
CAT = DATA.get("categories", {})


class InventoryStructureTests(unittest.TestCase):
    def test_schema_marker(self):
        self.assertEqual(DATA.get("schema"), "mjdi.inventory/1")

    def test_counts_match_the_filesystem(self):
        self.assertEqual(CAT["unit_tests"]["count"],
                         len(sorted((ROOT / "tests").glob("test_*.mojo"))))
        self.assertEqual(CAT["compile_fail_tests"]["count"],
                         len(sorted((ROOT / "tests" / "compile_fail").glob("*.mojo"))))
        self.assertEqual(CAT["crash_expected_tests"]["count"],
                         len(sorted((ROOT / "tests" / "crash_expected").glob("*.mojo"))))
        self.assertEqual(CAT["templates"]["count"],
                         len([d for d in (ROOT / "templates").iterdir() if d.is_dir() and d.name != "__pycache__"]))
        self.assertEqual(CAT["golden_examples"]["count"],
                         len([d for d in (ROOT / "examples").iterdir() if (d / "app.mojo").exists()]))

    def test_suite_total_is_the_sum_of_its_parts(self):
        expected = (
            CAT["unit_tests"]["count"]
            + CAT["compile_fail_tests"]["count"]
            + CAT["crash_expected_tests"]["count"]
            + len(CAT["strengthening_checks"])
            + CAT["templates"]["count"]
            + 1  # python tooling phase
            + 1  # e2e example
            + CAT["golden_examples"]["count"]
        )
        self.assertEqual(CAT["suite_check_total"], expected)

    def test_coverage_gates_are_distinct_and_passing(self):
        gates = DATA["coverage_gates"]
        self.assertEqual(gates["library_api_surface"]["exit_code"], 0)
        self.assertEqual(gates["example_api_surface"]["exit_code"], 0)
        self.assertIn("API-surface coverage:", gates["library_api_surface"]["summary"])
        self.assertNotIn("behavioral", DATA["counting_rules"]["suite_check_total"])

    def test_benchmarks_are_never_counted(self):
        total = CAT["suite_check_total"]
        bench = len(DATA["benchmarks"]["files"])
        self.assertGreater(bench, 0)
        self.assertNotIn(str(bench), str(total))

    def test_historical_reconciliation_exists(self):
        hist = DATA["historical"]
        self.assertIn("54", hist["resolution"])
        self.assertIn("55", hist["resolution"])


class InventoryFreshnessTests(unittest.TestCase):
    def test_check_mode_reports_current(self):
        result = subprocess.run(
            [sys.executable, str(GEN), "--check"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_report_quotes_the_derived_total(self):
        text = REPORT.read_text(encoding="utf-8")
        self.assertIn(f"**Suite check total: {CAT['suite_check_total']}**", text)
        # No stale hand-maintained counts of the previous release.
        self.assertNotIn("75/75", text)


class DocumentationCountTests(unittest.TestCase):
    def test_current_docs_do_not_quote_stale_suite_totals(self):
        """Current-version documents must not quote an unreconciled suite
        figure. The 0.10.0 documents quote the inventory; the archived
        0.7.0 snapshot, historical CHANGELOG entries, and per-release
        reports are exempt."""
        inventory_total = str(CAT["suite_check_total"])
        # docs/changelog.md and docs/release-report-*.md are release
        # history: their per-release figures describe those releases and
        # are never rewritten.
        checked = 0
        for path in (ROOT / "docs").glob("*.md"):
            if path.name == "changelog.md" or path.name.startswith(
                "release-report-"
            ):
                continue
            text = path.read_text(encoding="utf-8")
            for match in re.findall(r"\b(\d{2,3})/\1 checks\b", text):
                checked += 1
                self.assertEqual(
                    match,
                    inventory_total,
                    f"{path.name} quotes stale suite total {match}/"
                    f"{match}; the inventory says {inventory_total}",
                )
        self.assertGreater(checked, 0, "no suite totals found in docs — quote the inventory")

    def test_readme_quotes_the_inventory_total(self):
        text = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn(
            f"{CAT['suite_check_total']}/{CAT['suite_check_total']}",
            text,
            "README must quote the authoritative suite total",
        )


if __name__ == "__main__":
    unittest.main()
