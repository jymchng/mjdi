# Migrating from 0.7.0 to 0.8.0

This guide covers the **actual implemented changes** between mjdi 0.7.0
and 0.8.0 (the P1 enhancement set, released 2026-11-20 on
`mojo 1.2.0 (2016d0cd)`). Every statement here is backed by the 0.8.0
release itself: the changelog entry, the compile-fail fixtures, and the
75-check suite that shipped with it.

## The short version

**Most applications need no changes at all.** 0.8.0 is an additive
release: no 0.7.0 API was removed, renamed, or re-typed, and every
`Container[registry]` spelling keeps its meaning — the new container
parameters (`traced`, `collect_stats`, `reentrancy_guard`) all have
defaults that reproduce 0.7.0 semantics. The only code that must change
is third-party provider integrations that implement mjdi's internal
contracts directly (see [Changed contracts](#changed-contracts-for-third-party-providers)).

Verify with:

```sh
pixi install -e default          # same toolchain: mojo 1.2.0 (2016d0cd)
pixi run mojo build -I . path/to/your/app.mojo
pixi run bash scripts/run_tests.sh   # in the mjdi checkout
```

## New capabilities you can adopt incrementally

Nothing below is required; each is an opt-in improvement over 0.7.0
practice.

### Before/after: asserting runtime configuration

0.7.0 pattern — ad-hoc probes before constructing the container:

```mojo snippet
# 0.7.0: hand-rolled checks
if app.missing_value_count() > 0:
    raise Error("values are missing")  # which ones? print and hope
```

0.8.0 — the typed inventory and the structured validation, with the
assertion family from `mjdi/testing.mojo`:

```mojo snippet
# 0.8.0: typed inventory + structured validation + assertions
from mjdi.testing import assert_missing_values, assert_validate_runtime

assert_missing_values(app)              # fails with the missing types listed
assert_validate_runtime(app)            # structured RuntimeValidation report
```

### Before/after: replacing a binding in tests

0.7.0 pattern — build a second registry for the test double:

```mojo snippet
# 0.7.0: duplicate the whole registry with the test double in place
comptime test_registry = Registry()
    .register[Clock]()
    .register_value[Config](),   # ...everything again, one line changed
```

0.8.0 — the override family expresses intent and is compile-checked:

```mojo snippet
# 0.8.0: start from the production registry, override one service
comptime test_registry = (
    Registry()
    .override_value[Config](),   # head-first precedence: the override wins
)
```

Overriding an unregistered service, or registering the same service
again after an override, is now a **compile-time error** (pinned by the
`cf_override_missing_target` and `cf_override_then_register_duplicate`
fixtures).

### Before/after: resource-safety brackets

0.7.0 pattern — manual `close()` on every exit path:

```mojo snippet
# 0.7.0: the error path must remember to close
var scope = app.create_scope()
result = run(scope)   # if this raises, the scope leaks until app.close()
scope.close()
```

0.8.0 — the lexical guards close on normal completion **and** on every
error path (destructor backstop verified by `tests/test_guards.mojo`):

```mojo snippet
# 0.8.0: closing is guaranteed on all paths
from mjdi.guards import with_scope

result = with_scope(app, body)   # body receives the scope by reference
```

### Graph intelligence (new in 0.8.0)

`graph_json[registry]()` / `graph_dot[registry]()` export the
compile-time dependency graph deterministically (`mjdi.graph/1` schema),
`explain_resolution[registry, T]()` explains how a service resolves, and
`scripts/graph_diff.py` diffs two exports — useful in CI to catch
unintended wiring drift between releases of your own application. See
[Graph export](graph-export.md) and
[Explain resolution](explain-resolution.md).

## Changed contracts (for third-party providers)

These matter **only** to integrations that implement mjdi's internal
traits directly (the `use_*` registration authors). Application code
that only registers and resolves services is unaffected.

- `ProviderSpec.validate_with` gained a `rest` parameter — the chain of
  providers registered before the node — so override descriptors can
  validate their target at container construction. Implementations must
  accept the new parameter.
- `describe_value_slots` and `collect_cached_services` joined the
  `RuntimeChain` contract; `node_count` and `service_index` joined
  `ProviderChain`; `graph_nodes` / `graph_edges` / `explain_service`
  joined the chain's comptime surface.
- `ProviderContext.singleton_copy` is now `mut self` (cache-hit
  recording); `ProviderContext` gained the `note_factory_run`
  observability hook (default no-op — overriding it is optional).

The generated [API reference](api-reference.md) is the source of truth
for the current signatures; CI regenerates and diffs it, so it cannot
drift from the library.

## Behavior changes to be aware of

### The re-entrancy guard is on by default

New in 0.8.0 (P1-20): when a resolution re-enters a resolution of the
**same service** that is still in progress (a cycle invisible to the
compiler because construction code creates it), mjdi raises the
structured MJDI-R003 diagnostic instead of recursing to stack
exhaustion, as 0.7.0 did. Two consequences:

- Applications that dead-ended in a stack overflow under 0.7.0 now fail
  fast with the full resolution path in the message — fix the cycle.
- If a workload genuinely needs the old behavior during migration,
  `Container[registry, False, False, reentrancy_guard=False]` opts out;
  prefer fixing the cycle.

### Runtime messages embed diagnostic IDs

Crash and runtime diagnostics now carry their stable IDs
(`MJDI-R003`, `MJDI-A001`, ...). If your tooling matched 0.7.0 message
text exactly, update the patterns — or better, match on the ID, which
is pinned by `diagnostics/catalog.json` and never renumbered.

### Linear values: exactly-once destruction is compile-enforced

Double destruction of a linear value is now rejected at compile time
(`cf_linear_double_destroy`), and the failure-mode matrix (error-path
visitor cleanup, half-wired constructor cleanup) is documented in
[Linear patterns](linear-patterns.md). Code that compiled under 0.7.0
keeps compiling: the fixture pins what 0.7.0 already enforced, with
better diagnostics and a documented matrix.

### `create_scope` takes `mut self`

`Container.create_scope` records scope creation when tracing, so it now
requires a mutable receiver. Call sites that hold the container in a
`var` are unchanged; a call through a read-only binding no longer
compiles — bind the container to a `var` first.

## Ownership and lifetime semantics

**No ownership or lifetime rule changed between 0.7.0 and 0.8.0.** The
release added observability *about* the existing rules — the
construction-ordering contract is now defined and pinned by
`tests/test_construction_order.mojo` (depth-first construction,
innermost-first cache initialization, reverse-registration release order
with `pre_destruct`), and lifecycle tracing records the same events.
Use `traced=True` while migrating to *see* the lifetimes your
application already had:

```mojo snippet
comptime app_registry = Registry().register[UserService]()
var app = Container[app_registry, True]()   # traced: bounded event log
...                                          # trace_report() after close
```

## Diagnostics and IDE tooling

`diagnostics/catalog.json` (19 entries in 0.8.0) is machine-readable:
stable IDs, severities, stages, message patterns, causes, quick fixes,
and bad/good snippets. `ide/problem-matchers.json` turns the compiler
output into GitHub Actions annotations, and
`ide/vscode-example/tasks.json` shows the editor wiring. If you built
your own quick-fix tooling on 0.7.0's prose documentation, switch it to
the catalog — it is generated from the library sources and CI-checked.

## Compiler compatibility

Unchanged: mjdi 0.8.0 targets the same verified toolchain as 0.7.0
(`mojo 1.2.0 (2016d0cd)`); the platform matrix and its evidence tiers
are recorded in [Compiler compatibility](compiler-compatibility.md).

## Upgrade verification checklist

1. Install the same pinned toolchain (`pixi install -e default`;
   `pixi run mojo --version` must print 1.2.0 (2016d0cd)).
2. Rebuild your application — expect success with no source changes.
3. Run your test suite; if it matched 0.7.0 diagnostic text, update the
   patterns to the stable IDs.
4. Optionally turn on `traced=True` once and review `trace_report()` —
   a cheap audit that construction order matches your expectations.
5. In a copy of the mjdi checkout, run the full suite
   (`pixi run bash scripts/run_tests.sh`) and the coverage gates —
   the 0.8.0 release evidence is 75/75 suite checks and 100% API-surface
   coverage.
6. If you maintain a third-party `use_*` integration, recompile it
   against the new contract signatures (see
   [Changed contracts](#changed-contracts-for-third-party-providers)).

## See also

- [CHANGELOG (0.8.0 entry)](changelog.md) — the complete release note.
- [Testing patterns](testing.md) — the assertion family in context.
- [Composition-root templates](../templates/README.md) — starter
  structures that demonstrate the 0.8.0 patterns end to end.
