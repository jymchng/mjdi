# CLAUDE.md

Guidance for Claude when working in the mjdi repository. The canonical,
tool-agnostic agent guide is [`AGENTS.md`](AGENTS.md) — read it first; it
covers the design invariants, verified compiler facts, commands, and the
change process. This file only adds Claude-specific notes.

## Read in this order

1. [`AGENTS.md`](AGENTS.md) — invariants, commands, process.
2. [`docs/index.md`](docs/index.md) — the documentation map, with reading
   paths per role.
3. [`docs/architecture.md`](docs/architecture.md) — module boundaries and
   the compile-time/runtime split, before touching `mjdi/*.mojo`.
4. `skills/` — load the matching `SKILL.md` for the task (when present in the working environment)
   (`mjdi-wiring`, `mjdi-testing`, `mjdi-docs`).

## The two mistakes to never make

1. **Claiming a compile-time check without a fixture.** Every guaranteed
   rejection needs an entry in `scripts/run_tests.sh`'s `CF_CASES` table
   (compile-fail fixture asserting the diagnostic fragment). If you cannot
   demonstrate it, do not document it.
2. **Fighting the verified compiler quirks.** `comptime if` on the
   enclosing `Self`, and type equality in multi-parameter functions, can
   mis-evaluate on Mojo 1.2.0. The codebase routes such checks through
   free functions with explicit parameters (`chain_provides`,
   `_reject_duplicate`, `_reject_non_copyable_cached_factory`). Follow that
   pattern instead of "simplifying" it.

## Verification loop for any change

```sh
bash scripts/run_tests.sh            # 54 passed, 0 failed — no exceptions
python3 scripts/coverage_report.py   # 265/265, gate OK
python3 scripts/example_coverage.py  # 88/88, gate OK
```

All three from the project root. If the numbers in the docs (suite size,
coverage counts) drift from what these scripts print, fix the docs in the
same change.

## House rules

- License is MIT (`LICENSE`); keep the header-free source files as they are
  (no per-file license headers).
- Naming: structs/traits `PascalCase`; everything else `snake_case`
  (methods, variables, parameters, enums, files, packages).
- Scope boundary: mjdi stays a DI library — reject any change that adds
  framework functionality (HTTP, config loading, CLI, event bus, ...).
- When the user asks for deliverables, this repo ships as a versioned
  `.zip` (see `CHANGELOG.md` for the release history and current version).
