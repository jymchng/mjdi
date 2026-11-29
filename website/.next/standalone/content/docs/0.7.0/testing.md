# Testing with and of mjdi

This page covers both directions: how mjdi's own quality gates work (the
test suite, compile-fail fixtures, coverage methodology) and how to test
applications built on mjdi. Everything here runs on Mojo 1.2.0, where
`mojo test` does not exist — the suite is a set of standalone programs
driven by a shell script.

## The mjdi test suite

```sh
bash scripts/run_tests.sh          # or: bash scripts/run_tests.sh /path/to/mojo
```

The runner exits non-zero on any failure and prints one line per check.
Current state on `mojo 1.2.0 (2016d0cd)`: **55 passed, 0 failed**,
composed of:

| Layer | Count | What it proves |
|-------|-------|----------------|
| Unit tests (`tests/test_*.mojo`) | 22 | Runtime behavior: resolution, every provider kind, the third-party `use_*` family, scopes, aliases, values, custom construction, nested graphs, the scanner, lifecycle hooks (including a counted print-marker assertion for `pre_destruct` invocations). Each program ends with `print("PASS ...")`, which the runner greps for. |
| Compile-fail fixtures (`tests/compile_fail/cf_*.mojo`) | 18 | Structural rejections: each file **must fail to compile**, and the compiler output **must contain** the expected diagnostic fragment. |
| Crash-expected fixtures (`tests/crash_expected/*.mojo`) | 3 | Runtime misuses (unresolved `value()` read, scoped class provider resolved from the container, scoped factory product resolved from the container) abort with the exact diagnostic. |
| End-to-end example (`examples/e2e_example.mojo`) | 1 | The full walkthrough; output checked against `[info] User-42`. |
| Golden-output example runs | 10 | Every example application is executed and its printed output matched exactly. |

### Compile-fail tests

The harness (from `scripts/run_tests.sh`) compiles each fixture expecting
failure and asserts the message:

```bash
out=$(mojo build -I . tests/compile_fail/cf_missing_provider.mojo -o /tmp/mjdi_cf_out 2>&1)
# PASS requires: non-zero exit AND output matching "no provider is registered"
```

This is the strongest guarantee in the suite: not just "it fails" but "it
fails for the documented reason". The fixtures and their fragments are
cataloged in
[Compile-time validation](compile-time-validation.md#the-compile-fail-guarantee-verified).

### Crash-expected tests

Two misuses are runtime by nature and abort with a diagnostic:

- `crash_unresolved_inject.mojo` — reads `value()` on a never-populated
  marker ("was never resolved").
- `crash_scoped_from_container.mojo` — resolves a scoped provider from the
  container ("can only be resolved through a Scope").

The runner executes each and requires a non-zero exit **and** the diagnostic
text in the output.

### Golden-output verification

Every example's `main()` prints a deterministic report. The runner executes
each `examples/<name>/app.mojo` and greps for the expected golden string,
so any change in mjdi that alters observable behavior fails loudly. The
goldens are listed in the [Examples guide](examples-guide.md).

## Testing applications built on mjdi

### Pattern: one registry per test, built at comptime

Because registries are values and containers are cheap to construct, the
natural test pattern is: each test scenario declares its own `comptime`
registry, sets its values, resolves, and asserts. This is exactly what
`tests/test_scopes.mojo` does — three registries in one `main()`, one per
lifetime scenario:

```mojo
from std.testing import assert_equal

def main() raises:
    comptime reg = (
        Registry()
        .register_value[Config]()
        .register[DbService, provider_scope.singleton]()
    )
    var app = Container[type_of(reg)]()
    app.set_value[Config](Config("db://one"))
    var first = app.resolve[DbService]()
    app.set_value[Config](Config("db://changed"))
    assert_equal(app.resolve[DbService]().url(), "db://one",
                 "singleton was constructed only once")
    print("PASS")
```

Useful testing idioms, all verified in the suite:

- **Make construction observable.** A transient service that captures a
  value-provider value at construction turns "was it constructed once or
  twice?" into an assertion about the value it holds — no counters or mocks
  needed (see `tests/test_scopes.mojo`).
- **Test the error paths.** Missing value → resolve and expect the runtime
  error; factory failure → register a raising factory and assert the
  propagation (`tests/test_factories.mojo`).
- **Test compile-time guarantees** with the compile-fail harness above —
  a project-specific `compile_fail/` directory costs twenty lines of shell.
- **Assert introspection** — `type_of(reg).provides[T]()` /
  `scope_of[T]()` / `kind_of[T]()` let tests pin down registration shape
  without resolving anything (used by `tests/test_aliases.mojo`).

### What to test, per layer

| Layer | Test it with |
|-------|--------------|
| Service logic | Ordinary unit tests — construct inputs directly; no container needed. |
| Wiring correctness | One resolve of the root service; assert end-to-end output (the golden-output pattern). |
| Lifetime semantics | Value-provider snapshotting per lifetime (the singleton/scoped/transient trio in `test_scopes.mojo`). |
| Misconfiguration | Compile-fail fixtures per guarantee you rely on. |

## Coverage methodology

Mojo 1.2.0 has **no coverage instrumentation**, so mjdi measures coverage
statically, the same way for the library and the examples:

- `scripts/coverage_report.py` walks every public declaration in the
  library's modules and checks it is **referenced** from the executable
  artifacts (unit tests, compile-fail fixtures, crash-expected fixtures,
  the end-to-end example). Current: **270/270 declarations (100%)**.
- `scripts/example_coverage.py` does the same for every `def`/`struct` in
  each `examples/*/app.mojo`, checking references from that example's
  dedicated test file. Constructors are counted implicitly (every object
  the tests build runs `__init__`), and each example's `main()` is verified
  by the runner's golden-output execution instead. Current: **88/88
  declarations (100%)**.

Both scripts print a per-module table and enforce the **95% gate**:

```sh
python3 scripts/coverage_report.py
python3 scripts/example_coverage.py
```

Honest limits of the method, stated plainly:

- It is *declaration* coverage (every API surface exercised somewhere), not
  branch or line coverage. A declaration being referenced does not prove
  every branch inside it executed.
- The mapping is static; it cannot see dynamically dead branches that never
  run. That residual risk is covered the honest way — dedicated fixtures
  for the branches that matter (the compile-fail and crash-expected files
  exist precisely because of this).
- Constructor coverage is inferred, not traced.

The acceptance criteria treat the 95% gate as satisfied by this methodology
([Acceptance criteria → Test coverage](acceptance-criteria.md#test-coverage));
if your project needs branch-level numbers, wait for compiler
instrumentation and keep the static gate as the faster first line.

## Writing tests for a new mjdi feature

The suite's own layout is the template:

1. Unit test `tests/test_<feature>.mojo` — scenarios as registry/value
   triples, `assert_equal` throughout, `print("PASS test_<feature>")` last.
2. If the feature has a guaranteed compile-time rejection, add
   `tests/compile_fail/cf_<feature>.mojo` **and** register the expected
   fragment in the `CF_CASES` table of `scripts/run_tests.sh`.
3. If it has a guaranteed runtime abort, add to `crash_expected/` and the
   `CRASH_CASES` table.
4. Run `bash scripts/run_tests.sh` and both coverage scripts; the coverage
   gate will tell you if any new declaration is unreferenced.
