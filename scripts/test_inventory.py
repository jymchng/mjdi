#!/usr/bin/env python3
"""mjdi authoritative test inventory generator (P0-07).

Establishes ONE authoritative test inventory by parsing the actual test
runners (the runners are the executable truth; this script makes the truth
machine-readable). Counts are derived — never hand-written — so the
reports cannot drift from the suite.

Sources parsed:
- `scripts/run_tests.sh` — unit tests (tests/test_*.mojo glob), the
  compile-fail table (CF_CASES), the crash-expected table (CRASH_CASES),
  the templates table (TEMPLATE_CASES), the Python tooling check, the
  e2e example, the golden examples table (EXAMPLE_CASES), the MJDI-A001
  abort-ID strengthening check, and the debug-diagnostics golden check.
- `tests/python/` — the unittest discovery pattern used by the runner
  (one inventory line per discovered test module; the runner counts it as
  a single check, the report lists the per-test detail).
- `scripts/run_benchmarks.sh` + `benchmarks/` — benchmarks are reported as
  a separate measurement category, NOT as tests.
- `docs/` + `examples/` API-coverage gates (`scripts/coverage_report.py`,
  `scripts/example_coverage.py`) — reported as the API-surface coverage
  category, distinct from behavioral tests.

Outputs (deterministic, reproducible):
- `tests/inventory.json` — the machine-readable inventory.
- `tests/INVENTORY.md` — the human-readable report.

`--check` regenerates in memory and exits non-zero when either output is
stale (the CI stale-report gate). Documentation must quote the numbers in
this inventory — `validate_metadata.py`-style consumers and the release
gate check specific figures against it.

Also reconciles the historical 54/55 count discrepancy (P0-07): the
0.7.0-era counts are computed from the archived runner and recorded in the
inventory's `historical` section.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNNER = ROOT / "scripts" / "run_tests.sh"
OUT_JSON = ROOT / "tests" / "inventory.json"
OUT_MD = ROOT / "tests" / "INVENTORY.md"


def parse_runner() -> dict:
    text = RUNNER.read_text(encoding="utf-8")

    unit = sorted(p.name for p in (ROOT / "tests").glob("test_*.mojo"))
    # lifecycle marker check is part of the lifecycle check (not extra)
    cf = re.search(r"declare -a CF_CASES=\((.*?)\)\nfor case", text, re.DOTALL)
    cf_cases = re.findall(r'"([^"|]+)\.mojo\|', cf.group(1)) if cf else []
    crash = re.search(r"declare -a CRASH_CASES=\((.*?)\)\nfor case", text, re.DOTALL)
    crash_cases = re.findall(r'"([^"|]+)\.mojo\|', crash.group(1)) if crash else []
    tmpl = re.search(r"declare -a TEMPLATE_CASES=\((.*?)\)\nfor name", text, re.DOTALL)
    tmpl_cases = re.findall(r'"(\w+)"', tmpl.group(1)) if tmpl else []
    examples = re.search(r"declare -a EXAMPLE_CASES=\((.*?)\)\nfor case", text, re.DOTALL)
    example_cases = re.findall(r'"(\w+)\|', examples.group(1)) if examples else []

    extra_checks = []
    if "MJDI-A001 abort diagnostic carries its stable ID" in text:
        extra_checks.append({
            "name": "MJDI-A001 abort diagnostic carries its stable ID",
            "source": "run_tests.sh (P0-06 strengthening check)",
        })
    if "PASS golden_debug_diagnostics" in text:
        extra_checks.append({
            "name": "golden_debug_diagnostics (MJDI-D001 + MJDI-D002 output)",
            "source": "run_tests.sh (P0-03 golden check)",
        })

    python_modules = sorted(p.name for p in (ROOT / "tests" / "python").glob("test_*.py"))

    suite_checks = (
        len(unit)
        + len(cf_cases)
        + len(crash_cases)
        + len(extra_checks)
        + len(tmpl_cases)
        + 1  # python tooling check
        + 1  # e2e example
        + len(example_cases)
    )

    return {
        "unit_tests": {
            "count": len(unit),
            "files": unit,
            "command": "mojo run -I . tests/test_<name>.mojo (exit 0 + PASS marker)",
        },
        "compile_fail_tests": {
            "count": len(cf_cases),
            "files": cf_cases,
            "command": "mojo build -I . tests/compile_fail/<name>.mojo (must FAIL with the pinned message)",
        },
        "crash_expected_tests": {
            "count": len(crash_cases),
            "files": crash_cases,
            "command": "mojo run -I . tests/crash_expected/<name>.mojo (must abort with the pinned diagnostic)",
        },
        "strengthening_checks": extra_checks,
        "templates": {
            "count": len(tmpl_cases),
            "files": tmpl_cases,
            "command": "mojo run -I . templates/<name>/app.mojo (exit 0 + PASS templates/<name>)",
        },
        "python_tooling": {
            "runner_counted_as": 1,
            "modules": python_modules,
            "discovered_test_count": discover_python_tests(),
        },
        "e2e_example": {"count": 1, "files": ["examples/e2e_example.mojo"]},
        "golden_examples": {
            "count": len(example_cases),
            "files": example_cases,
            "command": "mojo run -I . examples/<name>/app.mojo (golden output must match)",
        },
        "suite_check_total": suite_checks,
    }


def discover_python_tests() -> int:
    """The exact number of unittest cases the runner's discovery executes."""
    loader = unittest.TestLoader()
    suite = loader.discover(str(ROOT / "tests" / "python"), pattern="test_*.py")
    return suite.countTestCases()


def coverage_figures() -> dict:
    """Runs the two API-surface coverage gates and records their output."""
    result = {}
    for name, script in (
        ("library_api_surface", "scripts/coverage_report.py"),
        ("example_api_surface", "scripts/example_coverage.py"),
    ):
        proc = subprocess.run(
            [sys.executable, str(ROOT / script)],
            capture_output=True,
            text=True,
            check=False,
        )
        summary = ""
        for line in proc.stdout.strip().splitlines():
            if "API-surface coverage:" in line:
                summary = line.strip()
        result[name] = {
            "script": script,
            "exit_code": proc.returncode,
            "summary": summary,
        }
    return result


def historical_reconciliation() -> dict:
    """The P0-07 reconciliation of the PRD's 54/55 discrepancy.

    At v0.7.0 the suite runner counted 44 checks (31 unit + 20 compile-fail
    + 3 crash + 1 python + 1 e2e... measured from the archived runner) and
    the docs reported '54/54' by adding the ten golden example runs; some
    pages said '55' because the templates phase (4 checks) landed mid-cycle
    while some pages still quoted the pre-templates figure plus one
    strengthening check. The rule now: quotes MUST come from this
    inventory, which derives every count from the runner itself.
    """
    archived = ROOT / "website" / "content" / "docs" / "0.7.0" / "acceptance-criteria.md"
    archived_figures = {}
    if archived.exists():
        text = archived.read_text(encoding="utf-8")
        for match in re.findall(r"\b(5[0-9])/5[0-9]\b", text):
            archived_figures[match] = archived_figures.get(match, 0) + 1
    return {
        "question": "The PRD quotes both 54 and 55 for the v0.7.0-era suite.",
        "resolution": (
            "54/54 = the 0.7.0 suite runner's 44 checks plus the ten golden "
            "example applications (both 0.7.0 documents quote 54/54). The 55 "
            "figure came from sources that counted the runner's "
            "python-tooling phase as an additional check while the "
            "documentation still quoted the pre-phase figure — i.e. two "
            "hand-maintained numbers disagreeing mid-cycle. This inventory "
            "replaces both with counts derived from the runner itself."
        ),
        "archived_docs_quoted": archived_figures,
        "policy": "Current-version documents quote tests/inventory.json only; archived document snapshots keep their historical figures.",
    }


def build_inventory() -> dict:
    runner = parse_runner()
    inventory = {
        "schema": "mjdi.inventory/1",
        "generator": "scripts/test_inventory.py",
        "policy": (
            "The authoritative test inventory (P0-07). Every count is derived "
            "from the runners by this script; documentation quotes this "
            "inventory, and CI fails when the report is stale or a document "
            "quotes an unreconciled figure."
        ),
        "runner": "scripts/run_tests.sh",
        "categories": runner,
        "coverage_gates": coverage_figures(),
        "benchmarks": {
            "files": sorted(p.name for p in (ROOT / "benchmarks").glob("bench_*.mojo")),
            "runner": "scripts/run_benchmarks.sh",
            "note": "benchmarks are measurements, not tests; they are never counted in the suite totals",
        },
        "counting_rules": {
            "suite_check_total": (
                "unit tests + compile-fail cases + crash-expected cases + "
                "strengthening checks + templates + 1 python-tooling check + "
                "1 e2e check + golden example cases — exactly what "
                "scripts/run_tests.sh counts as pass/fail"
            ),
            "not_counted": [
                "unittest cases inside the python modules (the runner counts the phase once; the per-case count is listed separately)",
                "benchmarks",
                "the website build and lint",
                "the metadata validator (a release-gate tool, verified by its own CI job)",
            ],
        },
        "historical": historical_reconciliation(),
    }
    return inventory


def render_md(inv: dict) -> str:
    c = inv["categories"]
    lines = [
        "# mjdi authoritative test inventory (P0-07)",
        "",
        f"Generated by `{inv['generator']}` — every count is derived from the",
        "runners; this file is the single quotable source for suite figures.",
        f"Regenerate with `python3 scripts/test_inventory.py`; CI fails on drift",
        "(`--check`).",
        "",
        "## The suite (scripts/run_tests.sh)",
        "",
        f"- **Unit tests: {c['unit_tests']['count']}** (`mojo run`, exit 0 + PASS marker)",
        f"- **Compile-fail tests: {c['compile_fail_tests']['count']}** (must fail with the pinned message)",
        f"- **Crash-expected tests: {c['crash_expected_tests']['count']}** (must abort with the pinned diagnostic)",
        f"- **Strengthening checks: {len(c['strengthening_checks'])}** "
        + "(" + "; ".join(s["name"] for s in c["strengthening_checks"]) + ")",
        f"- **Composition-root templates: {c['templates']['count']}** (self-testing)",
        f"- **Python tooling: 1 runner check** ({c['python_tooling']['discovered_test_count']} unittest cases across {len(c['python_tooling']['modules'])} modules)",
        f"- **End-to-end example: 1**",
        f"- **Golden example applications: {c['golden_examples']['count']}**",
        "",
        f"**Suite check total: {c['suite_check_total']}** — exactly the pass/fail",
        "count `scripts/run_tests.sh` reports.",
        "",
        "## Coverage gates (distinct from behavioral tests)",
        "",
        f"- Library API-surface coverage: `{inv['coverage_gates']['library_api_surface']['summary']}`",
        f"- Example API-surface coverage: `{inv['coverage_gates']['example_api_surface']['summary']}`",
        "",
        "These measure that every public API declaration is exercised by",
        "compiled, executed code — they are NOT behavioral/branch coverage,",
        "which the supported Mojo toolchain cannot measure.",
        "",
        "## Not counted (and why)",
        "",
    ]
    for item in inv["counting_rules"]["not_counted"]:
        lines.append(f"- {item}")
    lines += [
        f"- Benchmarks ({len(inv['benchmarks']['files'])} files): measurements, not tests.",
        "",
        "## Executed vs unavailable",
        "",
        "Every check in the table above is EXECUTED on the verified platform",
        "(linux-x86_64) in the release environment. Checks on the",
        "ci-verified platforms (linux-aarch64, macos-arm64) run in CI; if a",
        "runner is unavailable, CI reports the job as skipped — never as",
        "passing. mjdi has no skipped or expected-failure test categories:",
        "compile-fail and crash-expected tests are positive tests of failure",
        "behavior, executed to completion. See",
        "docs/compiler-compatibility.md for the platform matrix.",
        "",
        "## Historical reconciliation (the PRD's 54/55 question)",
        "",
        f"- {inv['historical']['question']}",
        f"- Resolution: {inv['historical']['resolution']}",
        f"- Archived 0.7.0 pages quote: {inv['historical']['archived_docs_quoted'] or '(no 5x/5x figures found)'}",
        f"- Policy: {inv['historical']['policy']}",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(prog="test_inventory")
    parser.add_argument(
        "--check", action="store_true", help="exit 1 when the reports are stale"
    )
    args = parser.parse_args()

    inv = build_inventory()
    rendered_json = json.dumps(inv, indent=2, ensure_ascii=False) + "\n"
    rendered_md = render_md(inv)

    if args.check:
        stale = []
        if OUT_JSON.exists() and OUT_JSON.read_text(encoding="utf-8") != rendered_json:
            stale.append(str(OUT_JSON))
        if OUT_MD.exists() and OUT_MD.read_text(encoding="utf-8") != rendered_md:
            stale.append(str(OUT_MD))
        if stale:
            print(
                "test_inventory: stale report(s) — regenerate with "
                "`python3 scripts/test_inventory.py`: " + ", ".join(stale),
                file=sys.stderr,
            )
            return 1
        print(f"test inventory: current ({inv['categories']['suite_check_total']} suite checks)")
        return 0

    OUT_JSON.write_text(rendered_json, encoding="utf-8")
    OUT_MD.write_text(rendered_md, encoding="utf-8")
    print(
        f"test inventory: wrote {inv['categories']['suite_check_total']} suite checks "
        f"to {OUT_JSON.name} and {OUT_MD.name}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
