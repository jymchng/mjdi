# AGENTS.md — guidance for AI coding agents working on mjdi

mjdi is a compile-time-first dependency injection library for Mojo 1.2.0.
This file tells you how to work in this repository without breaking its
guarantees. The invariants here are enforced by the test suite; do not
weaken them.

## What this project is

- A DI **library**, not a framework: no HTTP, routing, controllers,
  modules, middleware, ORM, configuration loading, CLI, or event buses.
  Do not add any of those.
- Compile-time-first: the provider set lives in the registry's *type*;
  graph validation runs at container construction (compile-time
  elaboration) and fails the build before any application code runs. The
  registry stores **metadata only — never instances** (runtime slots live
  in descriptor instances owned by a container's chain).
- Target compiler: `mojo 1.2.0 (2016d0cd)` only. There is no compatibility
  matrix to maintain.

## Non-negotiable design rules

1. **No string tokens or dynamic lookup** in resolution; everything is
   type-based and statically dispatched.
2. **No mutable global state.** Registries are immutable values;
   registration returns a new registry. (Note: Mojo 1.2.0 rejects
   module-level mutable variables outright.)
3. **No unsafe memory tricks.** The stdlib's `mark_initialized` +
   `Pointer.unsafe_write` construction path is deliberately not used
   (PRD rule). Two-phase construction (default-construct, then reflective
   field writes) is the only sanctioned reflective construction.
4. **Do not unwrap `Optional`/`Variant` storage** to extract generic
   arguments. Dependency types are known by marker traits whose static
   methods carry `Self.T` — never by descending into stdlib internals.
5. **Compile-time claims must be demonstrated.** Never claim a check exists
   without a compile-fail fixture asserting rejection *and* the diagnostic
   text. Runtime claims need a test or crash-expected fixture.
6. **Document every deviation** from the PRD's conceptual API in
   `docs/known-limitations.md` (the current list is deviations 1–5 plus the
   value-semantics lifetime model).

## Verified compiler facts (do not rediscover these)

`docs/technical-investigation.md` holds the 40-point feature matrix, each
row backed by an experiment in `experiments/`. The ones that bite most
often:

- `comptime if` conditions referencing the enclosing generic struct's
  `Self`, and type equality in multi-parameter functions, can
  **mis-evaluate** — route cross-node checks through free functions taking
  the chain type as an explicit parameter.
- Runtime trait-instance dispatch is reliable; the scoped-context check is
  answered at runtime for exactly this reason.
- Enums have no `__eq__`; compare `_get_enum_discriminant()`s.
- Trait methods without `self` must be `@staticmethod`; re-declaring a
  requirement in an inheriting trait is a "conflicting default
  implementations" error.
- `fn`, `@property`, `mojo test`, and `mojo package` do not exist in
  1.2.0 (use `def`; spell accessors as methods; drive tests with
  `scripts/run_tests.sh`; package with `mojo precompile`).

## Commands

```sh
# Full suite (must end: 54 passed, 0 failed)
bash scripts/run_tests.sh

# Coverage gates (95% minimum; currently 100%)
python3 scripts/coverage_report.py      # library API surface
python3 scripts/example_coverage.py     # example declarations

# Run one test / example / fixture
mojo run -I . tests/test_registry.mojo
mojo run -I . examples/basic_wiring/app.mojo
mojo build -I . tests/compile_fail/cf_missing_provider.mojo -o /tmp/out   # expect failure

# Compiler experiments (the POC history)
for e in experiments/exp*.mojo; do mojo run -I . "$e"; done

# Documentation integrity (links + placeholders)
python3 /path/to/verify_docs.py   # see repo tooling if vendored
```

Run everything from the project root (the directory containing `mjdi/`).

## Where things live

| Path | Contents |
|------|----------|
| `mjdi/` | The library (10 modules). Read `docs/architecture.md` before touching it. |
| `tests/` | Unit tests (`test_*.mojo`), compile-fail fixtures (`compile_fail/`), crash-expected fixtures (`crash_expected/`). |
| `examples/` | Twelve runnable applications, each with a dedicated test file and a golden output. |
| `templates/` | Four composition-root starter templates (self-testing, runner-gated). |
| `experiments/` | Compiler-feature verification programs (the POC evidence). |
| `scripts/` | Test runner, coverage gates, graph fixtures/diff, diagnostics and API-reference generators, benchmarks. |
| `tools/` | `graph_export.mojo` — the graph export runner producing the fixtures. |
| `benchmarks/` | The resolution/compile-time benchmark suite and `RESULTS.md`. |
| `diagnostics/` + `ide/` | The machine-readable diagnostic catalog + schema, problem matchers, and the editor example. |
| `tests/python/` | Python tooling tests (graph diff, diagnostics catalog, API reference). |
| `docs/` | The documentation set; `docs/index.md` is the map. |
| `skills/` | Agent skills for recurring tasks (wiring, testing, docs). Read the relevant `SKILL.md` before doing those tasks. |

## Adding code

**A new library feature:**
1. Write/extend the experiment first if it relies on an unverified compiler
   feature; record the finding in the investigation matrix.
2. Implement in `mjdi/`, keeping module boundaries acyclic (see
   `docs/architecture.md` for the import direction).
3. Add a unit test; add a compile-fail fixture for every new guaranteed
   rejection and register it in the `CF_CASES` table of
   `scripts/run_tests.sh`; add a crash fixture for runtime aborts
   (`CRASH_CASES` table).
4. Run the suite and both coverage gates; all must pass.
5. Update the docs set (`docs/`) — behavior that is not documented is a
   defect in this repo. Bump the version references and add a CHANGELOG
   entry.

**Naming** (PRD convention): structs and traits are `PascalCase`; methods,
functions, variables, parameters, enums, files, and packages are
`snake_case`.

## Adding documentation

- Docs describe **implemented, tested** behavior only. Never document a
  design target as if it worked.
- Code blocks presented as runnable must have been compiled and run on
  Mojo 1.2.0 before being committed.
- Keep the docs set coherent: update `docs/index.md` and the README
  documentation list when adding pages; keep counts (suite size, coverage
  numbers) accurate; run the docs integrity checker (relative links,
  anchors, no placeholders).

## Style notes for agents

- The test runner greps `PASS` lines from unit tests; end every unit test
  with `print("PASS test_<name>")`. Python tooling tests live in
  `tests/python/` and run through `python3 -m unittest discover` (wired
  into `scripts/run_tests.sh`).
- Diagnostics are user-facing: every new `comptime assert` message must
  start with `mjdi:`, name the offending types (use `type_name[T]()`), and
  tell the user what to do. Add the message to `docs/diagnostics.md`.
- Prefer extending the existing `use_*` / `register_*` families over new
  top-level concepts; third-party-type support flows through
  `docs/third-party.md`.
