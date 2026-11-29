# OWNERS

This file records who owns and maintains the mjdi repository. It follows
the conventional approvers/reviewers model: **approvers** can merge changes
into a area, **reviewers** are the people to request review from.

> The repository currently has no individual maintainers on record. The
> entries below are intentionally generic placeholders for the ownership
> structure — replace `mjdi-maintainers` with real handles when the project
> has them. Until then, treat the maintainers group as the single owner of
> every area.

## Approvers (project-wide)

- `mjdi-maintainers` — everything under `mjdi/`, `tests/`, `examples/`,
  `experiments/`, `scripts/`, `docs/`, `skills/`, and the root files
  (`README.md`, `CHANGELOG.md`, `LICENSE`, `OWNERS.md`, `CLAUDE.md`,
  `AGENTS.md`, `llms.txt`, `llms-full.txt`).

## Reviewers by area

| Area | Reviewers |
|------|-----------|
| `mjdi/*.mojo` (library core: registry, provider, container, graph) | `mjdi-maintainers` |
| `mjdi/dependency_graph.mojo`, `mjdi/dependency_scanner.mojo` (validation and reflection) | `mjdi-maintainers` |
| `tests/` and `scripts/run_tests.sh` | `mjdi-maintainers` |
| `examples/` and `scripts/example_coverage.py` | `mjdi-maintainers` |
| `docs/`, `README.md`, `llms.txt`, `llms-full.txt` | `mjdi-maintainers` |
| `skills/`, `CLAUDE.md`, `AGENTS.md` | `mjdi-maintainers` |
| `experiments/` (compiler-feature verification) | `mjdi-maintainers` |
| `LICENSE`, `OWNERS.md` | `mjdi-maintainers` |

## Ownership rules

1. **Every PR needs one approval** from an approver for the touched areas.
2. **Library-core changes** (`mjdi/*.mojo`) additionally require:
   - the full suite green (`bash scripts/run_tests.sh`),
   - both coverage gates at 100% or an explicit, documented exception
     (`python3 scripts/coverage_report.py`,
     `python3 scripts/example_coverage.py`),
   - compile-time guarantees changed or added must come with a
     compile-fail fixture asserting rejection *and* diagnostic text.
3. **Documentation changes** must keep the docs' verified-code rule: code
   blocks shown as runnable must have been compiled and run on the target
   compiler before merge.
4. **License changes** require unanimous approval of all listed approvers.

## How to update this file

Add your handle under the area you maintain, or add a new area row. Keep
the file in sync with reality — an OWNERS file that lists people who do not
review is worse than an honest placeholder.
