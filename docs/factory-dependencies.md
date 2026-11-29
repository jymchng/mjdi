# Factory dependency metadata (P2-12)

Factories are opaque at compile time — the graph validator cannot see
what a `def() raises -> T` function resolves. **Declared factory
dependencies** close part of that gap: up to three dependencies the
factory will resolve can be declared at registration, and the declared
edges then participate in compile-time graph validation.

```mojo snippet
def make_report(clock: Clock, logger: Logger) raises -> TimedReport:
    return TimedReport(clock.now(), logger.name())

comptime reg = (
    Registry()
    .register[Clock]()
    .register[Logger]()
    .register_factory_with_deps[TimedReport, make_report, Clock, Logger]()
)
```

The third-party spelling is `use_provider_with_deps` (same parameters).

## What the declaration buys

- **Registration checking** — a declared dependency that is not
  registered fails the build (`MJDI-E027`): the declared graph cannot
  silently reference an absent provider.
- **Cycle detection** — a cycle that passes through a declared factory
  edge is rejected at compile time (`MJDI-E015`, factory-declared
  variant). Undeclared (opaque) factory behavior remains invisible to
  the cycle walk, exactly as before.
- **Lifetime validation** — a singleton factory declaring a scoped
  dependency is rejected (`MJDI-E016`, factory-declared variant): the
  scoped instance would outlive its scope.
- **Graph exports** — declared edges render in `graph_json`
  (`"declared"` relations naming the factory service), `graph_dot`
  (dotted edges labeled `declared`), and `explain_resolution` (the
  explanation names the declared factory dependency).
- **The `NoDep` sentinel** — `is_declared_dep[T]()` distinguishes a real
  declared dependency from the `NoDep` default; tools can filter declared
  edges from ordinary consumer edges.

## What stays opaque

An undeclared factory can still resolve anything the registry provides at
runtime — declared metadata does not *restrict* the factory; it *documents*
part of it for validation. The boundary is explicit:

- declared dependencies: validated, rendered, explained;
- everything else the factory does: runtime behavior, subject to the
  runtime guards (re-entrancy detection `MJDI-R003`), and documented as
  undetectable in `docs/known-limitations.md` §4.

## Parameters

`register_factory_with_deps[T, factory, D1, D2 = NoDep, D3 = NoDep, scope = transient]()`:

- `D1` is required when using this spelling (declare one, two, or three
  dependencies — unused slots stay `NoDep`);
- the cached scopes (`singleton` / `scoped`) apply to the factory product
  exactly like `register_factory`, with the same `Copyable` requirements.

The declared dependencies resolve through the **resolving context** at
factory-run time (container singletons from the container, scoped ones
from the resolving scope — the same per-context rules as `Inject`).

## Tests

`tests/test_factory_deps.mojo` pins the sentinel probe, registration
resolution, JSON/DOT/explanation rendering, and the compile-time
rejections; `tests/compile_fail/cf_factory_dep_unregistered.mojo` pins
the unregistered-declaration rejection. The runner-gated example is
`examples/bundled_modules/` (bundles + declared factory dependencies).
