# mjdi examples

Ten small, self-contained applications that demonstrate mjdi end to end.
Each directory is a runnable Mojo package: `app.mojo` declares services,
wires them with a compile-time registry, and prints a deterministic
report; a dedicated test file in `tests/` exercises every declared struct
and function of the example and asserts the golden output.

All examples run against Mojo 1.2.0. Run them from the **project root**:

```bash
mojo run -I . examples/basic_wiring/app.mojo
```

## The catalog

| # | Example | Demonstrates | Golden output |
|---|---------|--------------|---------------|
| 01 | [`basic_wiring`](basic_wiring/app.mojo) | Minimal automatic wiring: `Inject[T]` fields, class providers, one resolve builds the chain | `Hello, Mojo!` |
| 02 | [`value_providers`](value_providers/app.mojo) | Application-supplied configuration via `register_value` + `set_value`, `has_value`, scope value mirroring | `db://prod (retries=3) \| premium=on` |
| 03 | [`factory_providers`](factory_providers/app.mojo) | `register_factory`: construction owned by a plain function, per-resolve freshness, factory failure propagation (in tests) | `ok:users:1 \| ok:orders:2 \| ok:cache:1` |
| 04 | [`alias_bindings`](alias_bindings/app.mojo) | `register_alias`: lifetime inheritance from the target provider, transient contrast | `r1 \| r1 \| plain:r2` |
| 05 | [`singleton_lifecycle`](singleton_lifecycle/app.mojo) | `provider_scope.singleton`: one canonical construction per container, copies handed to consumers | `v1:charge-100 \| v1:charge-250` |
| 06 | [`scoped_sessions`](scoped_sessions/app.mojo) | `provider_scope.scoped` + `create_scope()`: per-unit-of-work instances, independent scopes, `close_scope()` | `session[req-1] ready \| session[req-2] ready \| session[req-1] ready \| session[req-3] ready` |
| 07 | [`custom_construction`](custom_construction/app.mojo) | Overriding the `Injectable.create` contract with a `DependencyResolver` to derive state | `attempts=5 delay=50 \| attempts=3 delay=120` |
| 08 | [`layered_app`](layered_app/app.mojo) | A four-layer dependency chain (controller → service → repository → gateway), mixed lifetimes, explicit `validate_registry` | `controller>valid;db:insert order-42` |
| 09 | [`transient_pipelines`](transient_pipelines/app.mojo) | Default transient lifetime: fresh instances per resolution, state isolation between consumers | `stage:alpha#1 \| stage:beta#2 \| stage:gamma#1 \| stage:a#1+stage:b#2` |
| 10 | [`mixed_providers_app`](mixed_providers_app/app.mojo) | Capstone: value + factory + class (singleton/transient/scoped) + custom `create` in one checkout application, plus compile-time registry introspection | `--usd-- ord-1;reserved:2/100;saved:ord-1:keyboard \| ... \| scopes=transient,transient,singleton,transient,transient,scoped` |

Legacy single-file example: [`e2e_example.mojo`](e2e_example.mojo) — the
PRD's developer-experience walkthrough, also executed by the test runner.

## Tests for every example

Each example has a matching test file `tests/test_example_<name>.mojo`
that runs as part of the normal test suite
(`scripts/run_tests.sh`). The tests:

- exercise **every** struct and function the example declares (this is
  what the coverage gate below measures),
- assert the example's golden `run_demo()` output end to end,
- cover the error paths that belong to the demonstrated feature (missing
  value, scoped-from-container rejection, factory failure, clamping
  branches).

```bash
mojo run -I . tests/test_example_value_providers.mojo
```

## Golden-output verification

`scripts/run_tests.sh` executes every example application and checks its
printed output against the expected golden string, so a change in mjdi
that alters observable behavior fails loudly:

```bash
bash scripts/run_tests.sh
```

## Coverage

Mojo 1.2.0 has no coverage instrumentation, so example coverage is
measured statically by `scripts/example_coverage.py` (same methodology as
the library's `scripts/coverage_report.py`): every `def`/`struct`
declaration in `examples/*/app.mojo` must be referenced from its
per-example test. Constructors are counted implicitly (every construct
the tests build runs `__init__`), and each example's `main()` is verified
by the runner's golden-output execution instead. The gate is **95%**;
the current suite covers **100%** of the example declarations.

```bash
python3 scripts/example_coverage.py
```
