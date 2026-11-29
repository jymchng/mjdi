# Changelog

All notable changes to mjdi. The library follows the PRD's naming and
packaging conventions; every entry below describes implemented, tested
behavior on the target compiler **Mojo 1.2.0 (2016d0cd)** unless stated
otherwise.

## 0.10.0 — P2: advanced capabilities and ecosystem expansion (2026-11-24)

The advanced-composition release: keyed/qualified registrations, multi-binding
collections, optional dependencies, provider decorators, assisted injection,
registry bundles, compile-time conditional provider selection, named and child
scopes, and declared factory dependency metadata — plus the ecosystem set
(the docs playground, expanded MCP tools, documentation quality gates, the
0.7 → 0.8 migration guide, a reproducible source-install path with release
integrity, and the security posture). All implemented against
`mojo 1.2.0 (2016d0cd)`; the authoritative inventory reports **114/114 suite
checks**, **814/814 (100%)** library and **166/166 (100%)** example
API-surface coverage, **55 diagnostic catalog entries**, **54 Python tooling
tests**.

**Added — dependency composition (P2-01 … P2-05, P2-07 … P2-10, P2-12)**

- **Named/keyed registrations (P2-01)** — multiple implementations of one
  abstraction coexist under compile-time key types: `register_keyed[T, K]()`,
  `register_keyed_value[T, K]()`, `register_keyed_factory[...]()`; the
  abstraction resolves through the new `Keyed[T, K]` provider kind and every
  lifetime (`transient`/`singleton`/`scoped`) is supported with the same
  Copyable rules as the unkeyed spellings. Duplicate `(service, key)` pairs
  are rejected (MJDI-E004 keyed variant), `DefaultKey` is reserved for
  unkeyed registrations (MJDI-E023), and keyed diagnostics name the pair.
- **Qualified dependencies (P2-02)** — `Inject[T, K]` selects a keyed
  registration; `Inject[T]` is `Inject[T, DefaultKey]` and fully backward
  compatible. Missing qualified providers fail compile-time validation
  (MJDI-E021, registration- and validation-time reports); an unkeyed resolve
  never matches a keyed-only abstraction (MJDI-E007 now carries a
  keyed-registrations hint naming the available keys); graph validation,
  `graph_json`, and `explain_resolution` understand qualifiers.
- **Multi-bindings (P2-03)** — `All[T]` resolves every implementation of `T`
  in registration order as a `List[T]`; an abstraction with no providers
  yields an EMPTY collection (documented, legitimate, inspectable with
  `count_all[T]()` and `graph_json`). Elements require `Copyable`
  (MJDI-E028); mixed lifetimes are supported (transient elements construct
  per resolution; cached elements come from the resolving context's cache);
  element graphs participate in cycle detection; a re-entrant collection
  resolution is rejected at runtime (MJDI-R007). Custom resolvers must opt
  in deliberately (`resolve_all` default raises MJDI-R006).
- **Optional dependencies (P2-04)** — `OptionalInject[T]` /
  `OptionalInject[T, K]`: absence is a runtime `present() == False`, never a
  validation failure; a PRESENT optional constructs through its provider, so
  construction failures still propagate and cycles through optional
  dependencies are still detected. Custom resolvers opt in (`resolve_optional`
  default raises MJDI-R005).
- **Provider decorators (P2-05)** — the `ProviderDecorator` trait
  (`resolution_started` / `resolution_succeeded` / `resolution_failed`, all
  defaulting to no-ops) wraps any supported provider via
  `register_decorated[...]`; hooks receive the resolution context, so a
  decorator resolves its own dependencies like any consumer. The wrapped
  provider's kind, scope, and ownership rules are preserved (the decorator
  chain is transparent to graph validation and reports the wrapped
  registration); failures propagate unchanged after the failure hook.
- **Assisted injection (P2-07)** — runtime construction parameters stay
  explicit: `register_assisted[T, P, factory]()`, the `Assisted[P]` field
  marker, and `container.assisted[T](param)` / `scope.assisted[T](param)`
  (the `DependencyResolver.resolve_assisted` capability, default MJDI-R008).
  Assisted services' `Inject` fields resolve through the compile-time-validated
  graph; the factory runs per construction (transient by design). Rejections:
  `resolve[T]()` on an assisted service (MJDI-E026), assisted construction of
  a non-assisted provider (MJDI-E030), a non-Injectable assisted service
  (MJDI-E024), reading an unpopulated `Assisted` field (MJDI-A002).
- **Registry bundles (P2-08)** — reusable registry fragments composed over
  any base with `add_provider[H, R]()` (generic functions or named comptime
  fragments); collision policy is the ordinary duplicate rule
  (MJDI-E004), composition is type-level and immutable, and bundles compose
  with keyed/multi/assisted registrations.
- **Conditional compilation providers (P2-09)** — compile-time platform/feature
  selection pattern: `comptime if` over compile-time constants selects the
  registration chain (verified patterns for platform variants and feature
  flags); the selected graph is the composed registry type — inspectable with
  `graph_json` and `registry_summary`. No runtime branching, no hidden
  conflicting implementations.
- **Named scopes and child scopes (P2-10)** — `create_scope(name)` (names are
  diagnostics/tracing metadata), `scope_name()`, and `scope.child_scope()`
  (copy-inherited caches: the child starts from the parent's cached
  singletons/values and owns its own cache afterwards; closing the child
  never closes the parent, and resolving after the parent's close is a
  documented no-promotion rule). Deterministic cleanup is pinned by
  `tests/test_child_scopes.mojo`.
- **Factory dependency metadata (P2-12)** —
  `register_factory_with_deps[T, factory, D1, D2, D3, scope]()` (and the
  third-party `use_provider_with_deps`) declares up to three runtime
  dependencies the factory resolves; declared edges join compile-time graph
  validation (unregistered declaration: MJDI-E027), cycle detection
  (MJDI-E015 factory-declared variant), and lifetime validation
  (MJDI-E016 factory-declared variant), and appear in `graph_json` /
  `graph_dot` / `explain_resolution` as explicit factory edges. Opaque
  factory behavior remains documented as runtime-only.

**Deferred with compiler evidence (P2-06, P2-11)**

- **Async factories (P2-06)** — deferred: `mojo 1.2.0` has no async/await
  model to integrate with (experiment `experiments/exp11_async_feasibility.mojo`
  records the evidence); the design note
  [`docs/async-factories.md`](docs/async-factories.md) states the decision and
  the conditions that would reopen it. No partial async abstraction shipped.
- **Borrowed/reference providers (P2-11)** — deferred: the ownership design
  (value semantics, copies for cached lifetimes) cannot hand out non-owning
  references through the provider machinery, and the supported compiler's
  borrow checker cannot prove reference validity across the descriptor
  boundary (experiment `experiments/exp12_borrowed_feasibility.mojo`);
  [`docs/borrowed-providers.md`](docs/borrowed-providers.md) records the
  decision. Borrow-style access exists where the compiler proves safety: the
  linear-service visitor overload and `All[T]`/`value()` borrows.

**Added — ecosystem (P2-13 … P2-18)**

- **Interactive playground (P2-13)** — the website's `/playground` route:
  verified example presets (taken verbatim from the runner-gated examples),
  per-preset dependency declarations, registry composition, provider/lifetime
  tables, real `mjdi.graph/1` graph output, the exact frozen runtime output,
  and compile-time validation views (a rejected fixture with the real
  compiler message); everything is precomputed at release time by
  `scripts/export_playground_artifacts.py` and provenance-labeled (no
  sandboxed compilation is claimed or attempted). See
  [`docs/playground.md`](docs/playground.md).
- **MCP improvements (P2-14)** — the `/api/mcp` endpoint grew structured,
  version-aware tools: diagnostic lookup by stable ID (against the
  55-entry catalog), API symbol lookup (against the generated reference),
  example search, release-notes lookup, and validated `mjdi.graph/1` graph
  ingestion (schema-checked, size-limited, read-only). Every tool is covered
  by tests; see [`docs/mcp-server.md`](docs/mcp-server.md).
- **Documentation quality gates (P2-15)** — `scripts/verify_docs.py` (link
  and anchor check, explicit code-block classification with the
  `mojo` / `mojo snippet` / `mojo pseudocode` / `text` convention, `mojo`
  blocks compiled against the toolchain, archived-version snapshot
  verification, stale-API-reference detection) wired into CI; see the
  [documentation quality gate](docs/testing.md#documentation-quality-gate-p2-15).
- **Migration guides (P2-16)** — [`docs/migration-0.7-to-0.8.md`](docs/migration-0.7-to-0.8.md)
  (the actual 0.8.0 API delta with before/after examples and verification
  steps) plus the guide structure future releases extend
  ([`docs/migration-guide-template.md`](docs/migration-guide-template.md)).
- **Package distribution (P2-17)** — a reproducible source-based install
  path: version-pinned zip artifacts with SHA-256 checksums, an install
  script (`scripts/install.sh`), and documented verification steps; the
  ecosystem survey and the recommended path are in
  [`docs/distribution.md`](docs/distribution.md).
- **Security and supply-chain posture (P2-18)** — `SECURITY.md` (reporting
  policy), release checksums + SBOM generation (`scripts/make_release.py`),
  the website/MCP security review, and the documented dependency/update
  policy ([`docs/security-posture.md`](docs/security-posture.md)).

**Changed**

- **Diagnostic catalog grew to 55 entries** — every P2 builder cataloged with
  its pinned ID (E021, E023, E024, E026, E027, E028, E030, R005 … R008,
  A002, and the keyed/factory-declared/report variants of the shared E002/
  E004/E007/E015/E016/R001/R002/R004 conditions). IDs E022 and E025 are
  recorded as reserved-never-emitted in the catalog's `retired_ids`.
- **`Inject[T]` is now `Inject[T, K: AnyType = DefaultKey]`** — the second
  parameter defaults, so every existing spelling compiles unchanged.
- **The `DependencyResolver` trait gained `resolve_optional`, `resolve_all`,
  and `resolve_assisted` raising defaults** (MJDI-R005/R006/R008) — custom
  resolvers opt in deliberately; `Container` and `Scope` implement all three
  from their compile-time registries.
- **`create_scope` gained an optional `name`**; `Scope.child_scope()`,
  `scope_name()`, `count_all[T]()`, and the keyed/value-slot query family are
  additive.

**Documentation**

- Ten new docs pages: keyed/qualified registrations, multi-bindings,
  optional dependencies, provider decorators, assisted injection, registry
  bundles, conditional providers, named and child scopes, factory
  dependencies, and the two feasibility notes (async factories, borrowed
  providers) — plus the ecosystem pages and the release report
  ([`docs/release-report-0.10.0.md`](docs/release-report-0.10.0.md)).


### Packaging and release pipeline fixes

- **`mojo precompile mjdi` now succeeds.** It failed on the previous sources with three errors that
  `mojo run -I .` never reports (it compiles only what a test uses): a dead
  `_reject_bad_assisted` import in `registry.mojo`, and two implicit copies of `CacheStats` in
  `container.mojo` (`return self._stats` → `.copy()`). No behaviour change.
- **The precompiled package is now importable.** A `.mojoc` takes its module name from the `-o` file
  name, so the old release asset `mjdi-<version>.mojoc` could only be imported as `mjdi-<version>`.
  Releases now attach `mjdi.mojoc` plus `mjdi-<version>-mojo-<compiler>.tar.gz`.
- **`scripts/build_mojoc.py`** precompiles, runs an example using only the result (no source tree on
  the import path), and writes a deterministic tarball and checksums.
- **One `SHA256SUMS` covers every release asset** (`make_release.py --include`), verified with
  `sha256sum -c` before publishing and printed in the release notes.
- **Workflows:** `setup-pixi` now points at `mojoproject.toml` (every CI run had failed on a missing
  `pixi.toml`); CI builds and smoke-tests `mjdi.mojoc` on every push; `release.yml` is
  verify → build → smoke on linux-x64/arm64 and macos-arm64 → publish, with a manual dry run; the
  Pages deploy is skipped unless `PAGES_ENABLED=true`.
- **Website:** the mobile drawers no longer set state in an effect (ESLint error); generated
  directories are ignored by ESLint/Prettier.

## 0.9.0 — P0 hardening: trust, correctness, and release readiness (2026-11-21)

The trust, correctness and release-readiness release: release metadata with
a single source of truth and CI enforcement, an evidence-based compiler
compatibility matrix, lifecycle safety diagnostics, deterministic close
semantics, an explicit lifecycle failure policy, stable diagnostic
identifiers across the whole library, an authoritative test inventory,
consistent runtime errors, and the alias/scope semantics hardening — all
implemented, all executed against `mojo 1.2.0 (2016d0cd)` (the authoritative
inventory reports **84/84 suite checks**, **491/491 (100%)** library and
**115/115 (100%)** example API-surface coverage, **54 Python tooling
tests**).

**Added — release metadata and compatibility (P0-01, P0-02)**

- **`release/manifest.json`** — the canonical release manifest
  (`mjdi.release/1`): version, title, date, target compiler (name, version,
  exact build), the full doc-version list, and the platform evidence tiers.
  **`scripts/validate_metadata.py`** validates every synced location
  (CHANGELOG heading, website package + docs versions + nav mapping, docs
  index, README status, llms.txt/llms-full.txt versioned URL, diagnostics
  schema marker) and `--tag` equality for release publishing. **`scripts/release_update_docs.py`**
  propagates the manifest into the mechanical locations. The CI `metadata`
  job fails on any drift; `release.yml` verifies the tag against the
  manifest before packaging. Historical doc versions are preserved intact.
- **`docs/compiler-compatibility.md`** — the evidence-based platform matrix:
  linux-x86_64 **verified** (the full suite ran in the release
  environment), linux-aarch64 and macos-arm64 **ci-verified** (SDK-published
  platforms with CI matrix jobs), emulation **experimental**, osx-x86_64 and
  windows **unsupported** (no SDK published). Tiers, definitions, and the
  recorded evidence are documented; no support claim exists without a
  recorded run.

**Added — lifecycle safety (P0-03, P0-04, P0-05)**

- **`debug_tracking=True`** (fifth specialization parameter of
  `Container`/`Scope`, default `False`) — opt-in lifecycle-safety tracking:
  a bounded `DebugLog` (`mjdi/observability.mojo`) records cache insertions
  and releases (read via `debug_report()`/`debug_count()`), `was_closed()`
  reports the close state, and dropping a tracked owner **without close
  while instances are cached prints one actionable diagnostic** —
  `MJDI-D001` (container) / `MJDI-D002` (scope) — naming the affected
  services and stating that their `pre_destruct` hooks did not run. The
  destructor diagnostics are print-only by compiler necessity (verified by
  `experiments/exp10_deinit_diagnostics.mojo`) and are pinned by the
  runner's golden-output check (`tests/golden_debug_diagnostics.mojo`);
  `tests/test_debug_tracking.mojo` pins the default specialization's
  silence and the tracked log contents. `docs/lifecycle-safety-diagnostics.md`
  documents the tracked/untracked boundary (value slots, transients, linear
  services, consumer copies are deliberately not tracked).
- **`docs/close-semantics.md`** — the exact close contract, pinned by
  `tests/test_close_semantics.mojo`: reverse-registration-order release,
  idempotent repeated close (no double destruction), valid re-constructing
  resolution after close, value slots surviving close, `was_closed()`
  transitions, active consumer copies unaffected, empty-cache close, and
  container/scope close independence (no nested scopes by design).
- **`docs/lifecycle-failure-policy.md`** — the failure contract, pinned by
  `tests/test_lifecycle_policy.mojo`: `pre_destruct` is non-raising by
  design (release paths cannot propagate), every cached instance is released
  in one pass regardless of sibling hook behavior, exactly one cleanup
  attempt per cached lifetime, and a raising `post_construct` discards the
  half-built instance (nothing cached, no `pre_destruct`).

**Added — diagnostics and runtime errors (P0-06, P0-08)**

- **Pinned diagnostic IDs across the whole library** — every diagnostic
  message now embeds its `[diagnostic MJDI-XXX]` code; the ID policy
  (never renumbered, never reused after retirement, one condition = one ID
  shared only by registration/validation-time report variants) lives in
  `docs/validation-output-contract.md`. `scripts/gen_diagnostics.py` pins
  the IDs, scans **all** library modules for message builders (no drift in
  either direction), and validates every builder embeds its ID; the catalog
  grew to **30 entries** with the previously-uncataloged diagnostics
  (circular dependency `MJDI-E015`, lifetime conflict `MJDI-E016`, the
  alias family `MJDI-E017`–`E019`, explain-resolution `MJDI-E020`).
  `tests/python/test_diagnostics.py` enforces the contract.
- **Consistent runtime errors** — the four runtime categories carry stable
  IDs, service context, operation, and remediation (`MJDI-R001` scoped
  access, `MJDI-R002` unset values, `MJDI-R003` re-entrancy,
  `MJDI-R004` factory failure). Factory failures are now **wrapped** with
  the type, operation, and the original cause preserved verbatim (the
  catalog's R004 contract became real); the failure mode is unchanged.
  `docs/runtime-error-reference.md` and `tests/test_runtime_errors.mojo`
  pin the contract.

**Added — inventory and semantics hardening (P0-07, P0-09, P0-10)**

- **The authoritative test inventory** — `scripts/test_inventory.py`
  derives every count from the runners (never hand-written) into
  `tests/inventory.json` + `tests/INVENTORY.md`, separates the four
  coverage categories (API-surface vs test counts vs behavioral vs
  not-measurable), reconciles the historical 54/55 discrepancy, and gates
  CI on staleness plus stale documentation quotes
  (`tests/python/test_inventory.py`). `docs/test-inventory.md` explains the
  counting rules and the executed/skipped/unavailable policy.
- **Alias semantics pinned** — `tests/test_alias_semantics.mojo` +
  `docs/alias-semantics.md`: aliases bind lifetimes not instances, the
  alias owns a separate per-context cache, the target is never constructed
  by alias resolution, lifetime inheritance for all three targets, exactly-
  once cleanup, last-registration-wins precedence, and alias chains are
  impossible by construction (`tests/compile_fail/cf_alias_target_alias.mojo`,
  `MJDI-E017`).
- **Scope behavior matrix pinned** — `tests/test_scope_matrix.mojo` +
  `docs/scope-behavior-matrix.md`: the full provider/lifetime/scope matrix
  including per-context singletons through scopes, per-scope scoped
  caching, container-rejection of scoped providers, and the value-slot
  mirroring/shadowing rules.

**Added — release engineering**

- **`scripts/release_gate.sh`** — the complete local release gate
  (toolchain identity, metadata, inventory, diagnostics, API reference, the
  full suite, both coverage gates, generated-file drift). CI runs the same
  checks per job; `docs/release-checklist.md` documents the process.

**Fixed**

- `override_missing_target_message` embedded the wrong diagnostic ID
  (`MJDI-E011`); it now carries its correct pinned ID `MJDI-E008`.
- The catalog documented a factory-failure message pattern that no code
  emitted; the MJDI-R004 wrapper makes the contract real.
- Dead `missing_provider_message` builder (imported but never called)
  removed with its unused import; the live `MJDI-E007` builder is cataloged.
- The catalog's `message_pattern` field was hand-maintained text that could
  drift; it is now derived from the builder sources.

**Compatibility** — additive except for two message-text clarifications
(diagnostic IDs appended to every message; factory failures wrapped with
the cause preserved). Failure modes, APIs, and semantics are unchanged; the
full classification is in `docs/migration-notes.md`. No existing test was
deleted or weakened; the compile-fail and runtime assertions were
strengthened with the stable IDs.


## 0.8.0 — the P1 enhancements (2026-11-20)

The complete P1 enhancement set: dependency-graph intelligence, developer
experience, testing and registry composition, diagnostics and IDE
tooling, resource safety, observability, performance, and linear-resource
ergonomics — all integrated, all tested (75/75 suite checks, 100%
API-surface coverage, 29 Python tooling tests).

**Added — dependency graph intelligence (EPIC A)**

- **`graph_json[registry]()`** (`mjdi/graph.mojo`) — a deterministic,
  versioned (`mjdi.graph/1`), machine-readable export of the
  compile-time dependency graph: nodes carry the service type, provider
  kind, registration source, effective lifetime, alias target, linear and
  copyable flags, scope requirement, and validation status with a
  machine-readable problems list; edges carry consumer, dependency,
  relation (`inject`/`alias`), provider kind, lifetime, and provided
  status. Registration order, byte-for-byte determinism, and **no
  validation**: invalid graphs export with problems marked so tooling
  can display them before the composition root compiles (P1-01).
- **`graph_dot[registry]()`** — the same graph as Graphviz DOT (per-kind
  fill colors, dashed alias edges, hexagonal linear nodes, red invalid
  borders).
- **`explain_resolution[registry, T]()`** — the "why is T resolved this
  way?" explanation: selected provider, registration source, effective
  lifetime, dependency chain with each dependency's kind/lifetime,
  construction path per provider kind, cache ownership, scope
  requirement (with the why), copyability constraint, and validation
  problems — all derived from the same chain lookups resolution
  dispatches through (P1-04). `registry_summary[registry]()` reports the
  provider count.
- **The interactive graph viewer** in the documentation website
  (`/graph-viewer`): zoom, pan, search, node selection with dependency
  inspection, provider/lifetime filters, alias visualization, cycle and
  invalid-node highlighting, dependency path highlighting, SVG/PNG/DOT
  export, responsive layout, dark/light themes — consuming **real**
  `mjdi.graph/1` exports (P1-02).
- **`tools/graph_export.mojo`** + **`scripts/export_graph_fixtures.sh`**
  — the export runner and fixture regeneration for the showcase,
  before, and after graphs; the website fixtures are the same bytes.
- **`scripts/graph_diff.py`** — the graph comparison utility (P1-03):
  added/removed services and dependencies, provider-kind, lifetime,
  alias-target, edge-relationship, and copyable changes; text and JSON
  output, `--strict`/`--warn` modes, `--ignore` categories, `--summary`,
  and CI-friendly exit codes (0 clean / 1 drift / 2 usage). Checked-in
  before/after fixtures are real exports; `tests/python/test_graph_diff.py`
  pins every category.

**Added — developer experience (EPIC B)**

- **`templates/`** — four complete composition-root starter templates
  (standard application, CLI application, long-running service, test
  application), each self-testing and runner-gated, each with a README
  documenting structure, wiring decisions, build/run instructions
  (P1-05).
- **Value-provider inventory** (P1-06): `Container.value_inventory()`,
  `missing_values()`, `missing_value_count()` — every registered value
  provider with its set/MISSING status, in registration order, without
  constructing a service or running a factory.
- **`Container.validate_runtime()` / `Scope.validate_runtime()`** (P1-07)
  — the structured `RuntimeValidation` (valid flag, problem count,
  report): missing runtime values (typed) and resolution-in-progress
  detection; never resolves, never runs factories.

**Added — testing and registry composition (EPIC C)**

- **`mjdi/testing.mojo`** — the assertion family (P1-08):
  `assert_missing_values`, `assert_value_inventory`,
  `assert_validate_runtime`, `assert_resolve_fails_with`,
  `assert_trace_count`, `assert_trace_last`, `assert_stats_line`, and
  the `_scope` companions.
- **The typed override family** (P1-09): `Registry.override[T, scope]()`,
  `override_value[T]()`, `override_factory[T, factory, scope]()` —
  explicit override semantics with compile-time duplicate and invalid
  override detection (compile-fail fixtures
  `cf_override_missing_target`, `cf_override_then_register_duplicate`),
  clear head-first precedence (the override wins every lookup and
  resolution; `set_value` follows the override), and unchanged alias
  override semantics.
- **`examples/testing_patterns`** — the runnable, tested catalog of the
  test-container/test-registry/override/scope-isolation/statistics
  patterns.

**Added — diagnostics and IDE tooling (EPIC D)**

- **`diagnostics/catalog.json`** — the machine-readable quick-fix catalog
  (P1-10): 19 diagnostics with stable IDs (MJDI-E###/R###/A###),
  severities, stages, message patterns, causes, quick fixes, docs links,
  and example bad/corrected snippets; generated from the library sources
  by `scripts/gen_diagnostics.py`, which also enforces that every
  `errors.mojo` message builder has an entry and that messages start
  with `mjdi:`.
- **IDE integration starter** (P1-11): `diagnostics/schema.json` (the
  catalog's JSON Schema), `ide/problem-matchers.json` (GitHub Actions
  annotations), `ide/vscode-example/tasks.json` (the editor example),
  and the runtime messages embed their diagnostic IDs (MJDI-R003).
- **Generated API reference** (P1-12): `scripts/gen_api_reference.py`
  regenerates `docs/api-reference.md` from the actual source
  declarations, organized into the P1-12 categories — signatures cannot
  drift; CI re-checks with `--check`.

**Added — resource safety and lifecycle ergonomics (EPIC E)**

- **`with_scope(container, body)`** (P1-13) and **`with_container`**
  (P1-14) — the lexical guards: the body runs with the scope/container
  by mutable reference and returns a result the guard forwards; closing
  is guaranteed on normal completion and every error path.
- **`ScopeGuard` / `ContainerGuard`** — the ownership variants: exactly-once
  `close()` (idempotent) with `__deinit__` backstop that fires during
  error unwinding too (Mojo runs destructors while unwinding — verified
  by `tests/test_guards.mojo`); not `Movable` on purpose.
- **Lifecycle tracing** (P1-15): `Container[registry, traced=True]` (and
  scopes it creates) record a bounded (256-event), ordered,
  deterministic event log — value-set, construct, post-construct,
  cache-miss/insert/hit, factory-run, scope-create, pre-destruct,
  scope/container-close, linear-destroy — read via `trace_report()`,
  `trace_count()`, `trace_event(i)`, `trace_overflowed()`. Pull model;
  no logging dependency; disabled by default with the recording code
  compiled away.
- **Cache statistics** (P1-16): `Container[registry, False, True]` —
  hits, misses, constructions, insertions, releases, factory_runs,
  scope_creations (`stats_snapshot()`, `stats_report()`,
  `reset_stats()`); per-owner (container/scope); disabled by default.

**Added — performance and runtime correctness (EPIC F)**

- **The benchmark suite** (P1-17): `benchmarks/bench_resolution.mojo`
  (transient/singleton/scoped/factory/alias/nested resolution, cache
  hit and miss paths, scope lifecycle, `with_scope` guard) with
  `@inline(.never)`-guarded operations so the optimizer cannot
  eliminate the measurement, `benchmarks/bench_compile_check.mojo` +
  build timing for compile-time validation, `scripts/run_benchmarks.sh`
  (median of 3 runs), and recorded results with the v0.7.0 baseline
  comparison in `benchmarks/RESULTS.md` (nested wiring unchanged,
  compile-time validation unchanged, the guarded paths carry the
  documented ~7 ns/op re-entrancy-guard cost with the opt-out).
- **The construction ordering contract** (P1-18), defined and tested:
  depth-first construction (pre-order entry, post-order completion —
  dependencies finish before consumers), innermost-first cache
  initialization, resolution-order factory execution, and
  **reverse-registration release order** with `pre_destruct` per
  instance; `tests/test_construction_order.mojo` pins the full sequence.
- **The concurrency contract** (P1-19): documented — the supported
  compiler ships no threading primitives; containers/scopes are
  single-threaded per contract, separate containers per thread are the
  sanctioned shape, external synchronization makes sharing correct.
- **The re-entrancy guard** (P1-20): runtime detection of recursive
  resolution (custom-`create`-mediated cycles, direct and indirect) on
  by default — per-service active flags plus a 32-entry index stack,
  the full path in the diagnostic (MJDI-R003), guard-state cleanup after
  errors, scope-level tracking, and the
  `reentrancy_guard=False` opt-out; the cross-container factory
  recursion boundary is documented (thin factories cannot capture the
  resolving container; detecting their own-container recursion would
  require forbidden mutable global state).

**Added — linear resource improvements (EPIC G)**

- **`examples/linear_resources`** (P1-21) — the resource showcase: a
  transaction (nested shared pool that survives), a failing file lease
  (error-path cleanup), and a lock token — with the traced linear
  construction/destruction sequence.
- **Linear destruction diagnostics** (P1-22): the failure-mode matrix —
  compile-enforced exactly-once destruction
  (`cf_linear_double_destroy`), error-path visitor cleanup, half-wired
  constructor cleanup — documented in `docs/linear-patterns.md`.

**Changed**

- `Container`/`Scope` gained three defaulted comptime parameters —
  `traced: Bool = False`, `collect_stats: Bool = False`,
  `reentrancy_guard: Bool = True` — so existing `Container[registry]`
  spellings and behavior are unchanged.
- `Container.create_scope` now takes `mut self` (it records scope
  creation when tracing); scopes inherit the container's
  tracing/statistics/guard configuration.
- `ProviderContext.singleton_copy` is now `mut self` (it records cache
  hits); `ProviderContext` gained the `note_factory_run` observability
  hook (default no-op).
- `ProviderSpec.validate_with` gained a `rest` parameter (the chain of
  providers registered before the node) so override descriptors can
  validate their target at container construction.
- `describe_value_slots` (value inventory) and `collect_cached_services`
  (release accounting) joined the `RuntimeChain` contract;
  `node_count`/`service_index` joined `ProviderChain` (re-entrancy
  guard indices); `graph_nodes`/`graph_edges`/`explain_service` joined
  the chain's comptime surface (graph export).
- The test suite is now **75 checks** (32 unit-test programs, 22
  compile-fail fixtures, 3 crash-expected fixtures, the e2e walkthrough,
  12 golden example runs, 4 template runs, and the Python tooling
  checks); library API-surface coverage is **491/491 (100%)** and
  example coverage is **115/115 (100%)**.
- The documentation set grew by 17 pages (graph export/visualization/diff,
  explain resolution, composition roots, runtime validation, registry
  overrides, scope/container guards, lifecycle tracing, cache statistics,
  performance, construction ordering, concurrency, re-entrancy, linear
  patterns, IDE integration, and the regenerated API reference);
  `docs/index.md` re-maps the set. `llms.txt`/`llms-full.txt` regenerated.
- The website serves **0.8.0** as the latest version (144 doc pages)
  with 0.7.0 archived as a frozen snapshot, and ships the interactive
  graph viewer at `/graph-viewer`.

**Fixed**

- `docs/known-limitations.md` no longer claims visitors' errors skip
  linear destruction — the implementation destroys on the error path and
  the tests pin it (the stale text predated 0.7.0's error-path
  discipline).

## 0.7.0 — Injectable lifecycle hooks (2026-11-20)

**Added**

- The **`InjectableLifecycle` trait** (`mjdi/lifecycle.mojo`) — the opt-in
  lifecycle contract for injectables, with two **required** methods and no
  default implementations:
  - `post_construct(mut self) raises` — invoked inside the default
    `Injectable.create` after every `Inject` field is populated and before
    the instance is returned or cached. Fires on every transient
    resolution and once per canonical construction of singleton/scoped
    providers and alias sources. May raise: the error propagates out of
    `resolve`, nothing is cached, and the next resolution re-constructs.
  - `pre_destruct(mut self)` — invoked immediately before mjdi releases a
    cached canonical instance: `Scope.close_scope()` for a scope's cached
    instances (including singletons resolved through the scope) and the
    new `Container.close()` for the container's cached singletons, cached
    alias sources, and cached factory products. Non-raising by contract;
    the release (slot drop) happens right after the hook returns, and the
    next resolution re-constructs.
- **`Container.close()`** — the container-level explicit release
  (mirroring `Scope.close_scope()`): drops cached canonical instances,
  keeps value slots (configuration), re-constructs on the next resolve.
- Lifecycle wiring in the provider descriptors: `ClassProvider`,
  `FactoryProvider`, and `AliasProvider` slot releases notify
  `InjectableLifecycle` conformers through compile-time `conforms_to`
  gates (no runtime cost for types that do not declare the hooks);
  `ValueProvider` slots are deliberately exempt (configuration, not
  lifecycle state).
- Compile-fail fixture `cf_lifecycle_missing_pre_destruct` (a struct
  declaring the trait without implementing both hooks must not compile)
  and `tests/test_lifecycle.mojo` — post_construct ordering (the hook
  reads a resolved marker, which aborts if wiring had not finished),
  singleton/scoped/alias construction and re-construction after release,
  the factory-product exclusion (no `post_construct`) with its release
  hook firing, and counted `pre-destruct:` output markers verified by the
  runner (exactly 5).
- `docs/lifecycle.md` — the complete lifecycle guide (invocation matrix,
  exclusions, copy semantics, custom-`create` ownership, testing
  patterns); updates across the documentation set (API reference,
  injectable, usage, scopes and lifetimes, ownership and memory,
  compile-time validation, testing, FAQ, known limitations, index).

**Changed**

- The default `Injectable.create` invokes `post_construct` behind a
  compile-time `conforms_to(Self, InjectableLifecycle)` gate; a `create`
  override owns its own hook invocation.
- **Toolchain-verified release**: the whole tree now compiles, passes the
  full suite, and runs the experiments on the actual target compiler
  **Mojo 1.2.0 (2016d0cd)** (installed via pixi from the official
  `conda.modular.com/max` channel). Migrating to the real compiler
  surfaced four grammar/API changes, all fixed in-tree:
  - the `alias` keyword is gone — file-scope compile-time constants are
    `comptime NAME = VALUE`; file-scope docstrings are rejected (module
    documentation became `#` comments); struct fields cannot carry
    initializers; `fn` is removed (the codebase already used `def` only);
  - the struct decorator is spelled `@__annotation` (singular) and reads
    back through `reflect[T].annotations()` (a comptime tuple — the old
    `@__annotations` / `annotation_count` / `annotation_at` surface does
    not exist); on a generic `T` the annotation element is a
    compile-time-dependent value that supports no equality or conversion,
    so `is_linear[T]` recognizes the marker via
    `conforms_to(type_of(ann), LinearAnnotation)` — the marker value is
    now a typed `LinearMarker` whose payload keeps the canonical
    `"mjdi:linear"` literal;
  - the compiler cannot prove a negative `where conforms_to(...)` clause
    on a method required by a trait (`DependencyResolver.resolve`), so the
    value-returning `resolve` overloads dropped the clause — the
    `Movable & Deinitable` bounds alone keep the overloads provably
    disjoint from the linear visitor overload. The `register` overloads
    keep their clauses (plain methods, where the clause is provable at
    each concrete call site);
  - `out` arguments are not allowed on static methods, so the linear
    contract's construction is now the resolver-taking constructor
    overload `LinearService.__init__(out self, mut resolver)` (required,
    no trait default — a trait-default body cannot default-initialize an
    explicitly-destroyed `Self`), with the trait-provided
    `populate_fields[R](mut self, mut r)` doing the reflection walk on the
    receiver, and the linear error-path discipline (consume the value via
    `self^.destroy()` in every `except` before re-raising) enforced by the
    compiler.
- Library API-surface coverage: 270/270 declarations (100%); the suite is
  55 checks (23 unit, 18 compile-fail, 3 crash-expected, 1 end-to-end,
  10 golden-output examples), all green on the target compiler, plus the
  7 compiler-experiment programs (7/7 pass).

**Unchanged**

- The four regular provider kinds, the three lifetimes, the `use_*`
  third-party family, the lifecycle contract, and the website are
  behaviorally untouched; all prior fixtures pass unchanged.

## 0.6.0 — Linear services (2026-11-19)

**Added**

- **Linear-service support** built on Mojo linear types (structs that opt
  out of `Movable` and `Deinitable` and must be destroyed explicitly) and
  recognized through the `@__annotations(<comptime string>)` decorator:
  - `mjdi/annotations.mojo` — the canonical `mjdi_linear` annotation
    literal and the compile-time query `is_linear[T]()`, which reads a
    struct's annotation list back through `std.reflection`
    (`annotation_count()` / `annotation_at[i]`, verified by
    `experiments/exp7_annotations.mojo` — feature-matrix rows 30–33).
  - `mjdi/linear.mojo` — the `LinearService` trait (required
    `destroy(deinit self)` hook, default `init_into` in-place two-phase
    construction over `Inject` fields) and the `LinearProvider` descriptor
    (no runtime slot, `class_provider` kind, transient-equivalent
    lifetime, full graph validation of the linear service's own
    dependencies).
  - **No dedicated method names.** Linear services are handled entirely
    through *overloads of the existing API*, discriminated by trait bounds
    and `where` clauses instead of new methods:
    - the **linear overload of `register[T]()`** (`T: LinearService`)
      exists on both the empty registry and chained nodes; the regular
      overload carries `where not conforms_to(T, LinearService)`, so the
      two candidates are provably disjoint and overload resolution routes
      each type to exactly one of them. The linear overload requires the
      annotation and rejects duplicates (via the new relaxed-bound chain
      query `provides_any[T]`, which also lets every regular registration
      detect linear duplicates);
    - the **visitor overload of `Container.resolve[T](visitor)`**
      (`T: LinearService`) is the single sanctioned consumption path:
      constructs the linear service in place through
      `LinearService.init_into`, lends it to a thin visitor as a borrowed
      reference exactly once, then invokes the service's
      `destroy(deinit self)` immediately after the visitor returns. The
      value-returning `resolve[T]()` overload carries the same `where`
      clause, so linear types can never be handed out by value, and every
      cached/copied lifetime (singleton, scoped, value, cached factory)
      and alias participation is excluded by the `Movable & Deinitable`
      bounds — the linear lifetime is "constructed fresh per use,
      destroyed explicitly".
- Five compile-fail fixtures with dedicated diagnostics:
  `cf_linear_duplicate`, `cf_linear_missing_annotation`,
  `cf_linear_resolve_non_linear` (the trait-bound rejection),
  `cf_linear_resolve_unannotated`, `cf_linear_resolve_unregistered`
  (registered in the `CF_CASES` table).
- `tests/test_linear.mojo` — annotation query, relaxed-bound
  introspection, the default and the custom `init_into` construction
  paths, and per-use freshness across resolve cycles.
- `docs/linear-services.md` — the complete linear guide; updates across
  the documentation set (validation, diagnostics, API reference, ownership,
  usage, technical investigation, known limitations, index).

**Changed**

- `ProviderValidator.validate_class` (and `GraphValidator`'s
  implementation) accept `service: AnyType` so linear services run the
  same graph validation as regular class providers.
- The duplicate-detection guard for regular registrations dispatches
  through `provides_any`, so a linear registration for a type blocks
  re-registering it as class/value/factory/alias.
- Library API-surface coverage: 261/261 declarations (100%); the suite is
  52 checks (21 unit, 17 compile-fail, 3 crash-expected, 1 end-to-end,
  10 golden-output examples).

**Unchanged**

- The four regular provider kinds, the three lifetimes, the `use_*`
  third-party family, and the website are behaviorally untouched; all
  prior fixtures pass unchanged.

## 0.5.0 — Documentation website and MCP endpoint (2026-11-19)

**Added**

- The **`website/` directory** — a Next.js 16 application (TypeScript,
  Tailwind CSS 4, shadcn/ui, TanStack Query, ESLint, Prettier, Husky with a
  lint-staged pre-commit hook) that publishes the documentation set:
  - The `/docs` route renders `docs/*.md` directly from the repository at
    request time (single source of truth, no copied content): section
    navigation sidebar, per-page table of contents with GitHub-compatible
    anchors, Ctrl-K full-text search over titles/descriptions/sections,
    previous/next navigation, light/dark theme, responsive layout.
  - The `/` landing page: feature overview, a verified quickstart snippet
    that mirrors `docs/getting-started.md`, and a live MCP playground
    (TanStack Query) that speaks the real JSON-RPC protocol below.
- The **`/api/mcp` MCP endpoint** — a Model Context Protocol server
  (Streamable HTTP transport, JSON-RPC 2.0, stateless, read-only, CORS
  enabled) exposing the documentation to MCP-capable clients:
  - Tools: `list_docs`, `get_doc`, `search_docs`, `get_quickstart`,
    `get_api_reference`, `get_changelog`, `list_examples`, `get_example`.
  - Resources: every documentation page as `mjdi://docs/<slug>`
    (`text/markdown`).
  - Protocol-version negotiation for `2025-06-18`, `2025-03-26`,
    `2024-11-05`; correct JSON-RPC id echo (including batches); `-32700`,
    `-32600`, `-32601`, `-32602`, `-32603` error paths; `405` for
    `GET`/`DELETE`; `202` for notifications. Verified with an 18-case
    protocol test suite.
  - Documented in [`docs/mcp-server.md`](docs/mcp-server.md).
- New documentation pages served by both the website and the MCP endpoint;
  `llms.txt` and `llms-full.txt` regenerated to include them.

**Changed**

- `README.md` documents the website, the MCP endpoint, and website
  development commands.
- The documentation map in `docs/index.md` gained the MCP server page under
  Reference.

**Unchanged**

- The Mojo library itself: `mjdi/*.mojo` is identical to 0.4.0; the 46-check
  test suite, coverage reports, and examples are untouched.

## 0.4.0 — Third-party structures (2026-11-19)

**Added**

- The **`use_*` third-party registration family** — first-class support for
  structs you do not own and cannot conform to `Injectable` (Mojo declares
  trait conformance at the type-definition site):
  - `Registry.use_value[T]()` — the value-provider spelling for external
    types (same descriptor, validation, and diagnostics as
    `register_value[T]()`).
  - `Registry.use_provider[T, make_t]()` — the function-provider spelling
    for external types (same as `register_factory`).
  Both exist on the empty `Registry` and on every chained
  `ProviderRegistry` node, and participate fully in duplicate detection,
  graph validation, and compile-time introspection.
- **Cached factory scopes** — `register_factory` and `use_provider` accept
  an optional scope parameter: `provider_scope.singleton` invokes the
  factory once per container and hands out copies of the canonical product;
  `provider_scope.scoped` caches one product per `Scope` (released by
  `close_scope()`). Cached scopes require `T: Copyable`, checked at
  registration with a dedicated diagnostic
  ("singleton factory provider '...' requires the provided type to conform
  to Copyable"). The factory is still never invoked at registration or
  container construction — only at the first resolution that needs the
  product.
- New tests pinning the behavior: `tests/test_use_providers.mojo`
  (transient freshness, singleton/scoped caching observable through slot
  state and copy-canonical semantics, failure propagation, third-party
  types wired into `Injectable` services, compile-time introspection),
  compile-fail fixture `cf_cached_factory_not_copyable.mojo`, and
  crash-expected fixture `crash_scoped_factory_from_container.mojo`.
- `docs/third-party.md` — the complete third-party guide, plus updates
  across the documentation set (providers, usage, API reference,
  diagnostics catalog, core concepts, validation, known limitations, FAQ).
- Repository collaboration files: `CLAUDE.md`, `AGENTS.md`, `OWNERS.md`,
  root `CHANGELOG.md`, `skills/` agent skills, `llms.txt` /
  `llms-full.txt`, and the MIT `LICENSE` (replacing Apache-2.0).

**Changed**

- The not-Copyable diagnostic tail now reads "Make the type Copyable or use
  a transient provider" (previously "...transient class provider"), which
  is accurate for factory providers too.
- `FactoryProvider` descriptors carry their scope; `scope_of[T]()` reports
  it (transient by default, unchanged for existing registrations).

**Verified state at release**

- `scripts/run_tests.sh`: 46/46 checks pass (20 unit, 12 compile-fail,
  3 crash-expected, 1 end-to-end, 10 golden-output example runs).
- `scripts/coverage_report.py`: 230/230 library API declarations (100%),
  95% gate OK.
- `scripts/example_coverage.py`: 88/88 example declarations (100%), 95%
  gate OK.

## 0.3.0 — Documentation release

**Added**

- A complete documentation set in `docs/`, 17 new documents alongside the
  existing five:
  - [Getting started](docs/getting-started.md), [Tutorial](docs/tutorial.md)
    (every code block and output verified against Mojo 1.2.0), and
    [Core concepts](docs/core-concepts.md);
  - deep dives: [Providers](docs/providers.md),
    [Scopes and lifetimes](docs/scopes-and-lifetimes.md),
    [Dependency declaration](docs/dependency-declaration.md),
    [Injectable](docs/injectable.md),
    [Ownership and memory](docs/ownership-and-memory.md),
    [Patterns and best practices](docs/patterns.md);
  - correctness references: [Compile-time validation](docs/compile-time-validation.md)
    and a full [Diagnostics](docs/diagnostics.md) catalog (18 entries);
  - reference material: [API reference](docs/api-reference.md),
    [Examples guide](docs/examples-guide.md), [Testing](docs/testing.md),
    [FAQ](docs/faq.md), and a documentation [index](docs/index.md) with
    role-based reading paths.
- `README.md` documentation section rewritten to point at the full set.

**No library behavior changes.** The `mjdi/` package is unchanged from
0.2.0; all additions are documentation and this release's packaging.

## 0.2.0 — Examples release

**Added**

- `examples/` with **ten runnable example applications**, one per mjdi
  capability: `basic_wiring`, `value_providers`, `factory_providers`,
  `alias_bindings`, `singleton_lifecycle`, `scoped_sessions`,
  `custom_construction`, `layered_app`, `transient_pipelines`, and the
  `mixed_providers_app` capstone — each a runnable package with a
  deterministic report and a dedicated test file exercising every declared
  struct and function.
- Golden-output verification for every example in `scripts/run_tests.sh`.
- `scripts/example_coverage.py` — static coverage gate (95%) for the
  example declarations; the suite covers 100%.

**No library behavior changes** relative to 0.1.0.

## 0.1.0 — Initial library release

**Added**

- The compile-time-first DI core:
  - `Injectable` trait with the default two-phase construction contract and
    the `create` override point (`mjdi/injectable.mojo`);
  - `Inject[T]` dependency marker with `value()` / `is_resolved()` /
    `cloned()` (`mjdi/inject.mojo`);
  - the immutable, type-level `Registry` chain with `register`,
    `register_value`, `register_factory`, `register_alias`
    (`mjdi/registry.mojo`);
  - four provider descriptors (class/value/factory/alias) with compile-time
    uniqueness and validity checks (`mjdi/provider.mojo`);
  - compile-time graph validation — missing providers, duplicate
    registrations, dependency cycles, singleton→scoped lifetime conflicts,
    alias validity, Copyable requirements (`mjdi/dependency_graph.mojo`);
  - reflection-based dependency discovery and field population
    (`mjdi/dependency_scanner.mojo`);
  - `Container[registry]` and `Scope[registry]` with type-based resolution,
    value-provider slots, singleton/scoped caches, and scope value
    mirroring (`mjdi/container.mojo`);
  - compile-time diagnostic message builders (`mjdi/errors.mojo`).
- Scope support: `transient` (default), `singleton`, and `scoped` lifetimes
  with `create_scope()` / `close_scope()` semantics.
- The test suite: unit test programs, compile-fail fixtures, crash-expected
  fixtures, and the end-to-end example — driven by `scripts/run_tests.sh`.
- The static API-surface coverage methodology and gate
  (`scripts/coverage_report.py`).
- Six compiler experiments (`experiments/exp1_traits.mojo` …
  `exp6_evidence.mojo`) backing the 40-point feature-verification matrix.
- The core documentation set: `docs/architecture.md`, `docs/usage.md`,
  `docs/technical-investigation.md`, `docs/known-limitations.md`,
  `docs/acceptance-criteria.md`.

**Documented deviations from the PRD's conceptual API** (full list in
[Known limitations](docs/known-limitations.md)): `Container[type_of(registry)]`
spelling; `self.dep.value()` accessor; default-constructible Injectable
services; value providers split into compile-time registration + runtime
`set_value`; factory products transient by default with explicit cached
scopes available since 0.4.0.
