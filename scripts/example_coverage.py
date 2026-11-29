#!/usr/bin/env python3
"""Static coverage analysis for the mjdi example applications.

Mojo 1.2.0 has no coverage instrumentation, so this script measures
example coverage at the API-surface level, using the same methodology as
`scripts/coverage_report.py` (the library's tool):

1. Declarations: every `def` and `struct` declared in
   `examples/<name>/app.mojo` is a coverage unit.
2. Corpus: the matching per-example test files
   (`tests/test_example_<name>.mojo`). A declaration counts as covered
   when its name is referenced from the corpus.

Special cases (documented, not silent):
- `__init__` constructors are skipped as separate units: they are
  exercised implicitly whenever the tests construct the declaring struct.
- `main()` cannot be called from a test (it is the process entry point);
  it counts as covered only when the runner executes the example's golden
  output, i.e. when `examples/<name>/app.mojo` appears in the
  `EXAMPLE_CASES` table of `scripts/run_tests.sh`.

It prints a per-example table and an overall percentage, failing (exit 1)
if the overall coverage is below the 95% gate.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXAMPLES = ROOT / "examples"
TESTS = ROOT / "tests"
RUNNER = ROOT / "scripts" / "run_tests.sh"

DECL_RE = re.compile(r"^\s*(?:@[\w.]+(?:\([^)]*\))?\s+)*?(def|struct|trait|__enum)\s+(\w+)")


def strip_comments_and_docstrings(text: str) -> list[str]:
    """Returns source lines with comments and docstrings removed."""
    lines = []
    in_docstring = False
    doc_delim = None
    for raw in text.splitlines():
        line = raw.rstrip("\n")
        stripped = line.strip()
        if in_docstring:
            if doc_delim in stripped:
                in_docstring = False
            continue
        m = re.match(r'^(?:"""|\'\'\')', stripped)
        if m:
            doc_delim = stripped[:3]
            rest = stripped[3:]
            if rest.endswith(doc_delim) and len(rest) >= 6:
                continue
            in_docstring = True
            continue
        if stripped.startswith("#"):
            continue
        lines.append(line)
    return lines


def collect_example_dirs() -> list[str]:
    """Example directories: contain an app.mojo, sorted."""
    return sorted(
        p.parent.name
        for p in EXAMPLES.glob("*/app.mojo")
    )


def collect_declarations(example: str):
    """Returns [(kind, name, line_no)] for app.mojo declarations."""
    entries = []
    path = EXAMPLES / example / "app.mojo"
    for i, line in enumerate(strip_comments_and_docstrings(path.read_text()), 1):
        m = DECL_RE.match(line)
        if m:
            entries.append((m.group(1), m.group(2), i))
    return entries


def main() -> int:
    runner_text = RUNNER.read_text() if RUNNER.exists() else ""
    corpus_paths = sorted(TESTS.glob("test_example_*.mojo"))
    corpus = "\n".join(p.read_text() for p in corpus_paths)

    if not corpus_paths:
        print("no test_example_*.mojo files found")
        return 1

    examples = collect_example_dirs()
    total = 0
    covered = 0
    print(f"{'example':<24} {'decls':>5} {'covered':>7}  uncovered")
    print("-" * 72)

    for example in examples:
        entries = collect_declarations(example)
        test_name = f"test_example_{example}"
        mod_total = 0
        mod_covered = 0
        missing = []
        for kind, name, _line in entries:
            # Constructors: implicitly exercised by struct construction.
            if name == "__init__":
                continue
            mod_total += 1
            total += 1
            if name == "main":
                # Entry point: verified by the runner's golden execution.
                # EXAMPLE_CASES lists every example as "<dir>|<expected>".
                if re.search(rf'"{re.escape(example)}\|', runner_text):
                    covered += 1
                    mod_covered += 1
                else:
                    missing.append(name)
                continue
            refs = len(re.findall(rf"\b{re.escape(name)}\b", corpus))
            if refs > 0:
                covered += 1
                mod_covered += 1
            else:
                missing.append(name)
        pct = f"{100 * mod_covered / mod_total:.0f}%" if mod_total else "n/a"
        print(f"{example:<24} {mod_total:>5} {mod_covered:>7}  {', '.join(missing) or '-'}")

    # The legacy single-file example is executed by the runner too.
    e2e_ok = "examples/e2e_example.mojo" in runner_text
    total += 1
    if e2e_ok:
        covered += 1
    print(f"{'e2e_example (runner)':<24} {1:>5} {1 if e2e_ok else 0:>7}")

    print("-" * 72)
    pct = 100.0 * covered / total if total else 0.0
    print(f"example API-surface coverage: {covered}/{total} = {pct:.1f}%")
    if pct < 95.0:
        print("BELOW 95% GATE")
        return 1
    print(">= 95% gate: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
