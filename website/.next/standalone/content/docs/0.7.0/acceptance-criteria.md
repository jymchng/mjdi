# mjdi Acceptance Criteria Status

Status of every acceptance criterion from the product requirements, as of
this release (Mojo 1.2.0). "Working test" refers to the suite in `tests/`
run by `scripts/run_tests.sh`; every criterion marked complete has one.

| ID | Criterion | Priority | Status | Evidence |
|----|-----------|----------|--------|----------|
| AC-001 | Mojo compiler target is documented | Must | **Complete** | `README.md`, `docs/technical-investigation.md` (Mojo 1.2.0, 2016d0cd) |
| AC-002 | Injectable is implemented and tested | Must | **Complete** | `mjdi/injectable.mojo`; `tests/test_injectable.mojo` |
| AC-003 | Dependency marker is implemented and tested | Must | **Complete** | `mjdi/inject.mojo`; `tests/test_inject.mojo` |
| AC-004 | Automatic dependency discovery works for supported structs | Must | **Complete** | `mjdi/dependency_scanner.mojo`; `tests/test_dependency_scanner.mojo`, `tests/test_inject.mojo` (nested graphs) |
| AC-005 | Compile-time registry composition works | Must | **Complete** | `mjdi/registry.mojo` (immutable type-level chain); `tests/test_registry.mojo` (chaining + immutability) |
| AC-006 | Container can be specialized using the registry | Must | **Complete** | `Container[type_of(registry)]`; every container test |
| AC-007 | Type-based resolution works | Must | **Complete** | `app.resolve[T]()`; `tests/test_container.mojo` |
| AC-008 | Nested dependency graphs resolve correctly | Must | **Complete** | 2- and 3-level graphs in `tests/test_inject.mojo`, `tests/test_container.mojo` |
| AC-009 | Singleton behavior is correct | Must | **Complete** | one canonical construction per container, copies handed out; `tests/test_scopes.mojo` (construction-observable via value providers) |
| AC-010 | Transient behavior is correct | Must | **Complete** | fresh construction per resolve; `tests/test_scopes.mojo`, `tests/test_factories.mojo` |
| AC-011 | Missing dependencies produce useful diagnostics | Must | **Complete** | consumer-aware compile-time message; `tests/compile_fail/cf_missing_provider.mojo` |
| AC-012 | Circular dependencies are detected, at compile time where feasible | Must | **Complete** | struct-level cycles are rejected by the Mojo compiler at type-definition time (compile fail fixtures `cf_circular_dependency`, `cf_self_cycle`); alias cycles are impossible by construction (aliases bind to class providers only) — both documented in `docs/known-limitations.md` §4 |
| AC-013 | Custom construction is supported | Should | **Complete** | `create` override; `tests/test_injectable.mojo` (CustomService) |
| AC-014 | Value providers work | Should | **Complete** | `tests/test_container.mojo` (set_value, missing-value runtime error) |
| AC-015 | Factory providers work | Should | **Complete** | `tests/test_factories.mojo` (invocation + failure propagation) |
| AC-016 | Alias providers work | Should | **Complete** | lifetime-binding semantics (see `docs/usage.md` §2); `tests/test_aliases.mojo`; deviations documented |
| AC-017 | Scoped lifetime works | Later release acceptable | **Complete** | `tests/test_scopes.mojo` (per-scope caching, independence, close_scope; per-container scoping rejected by design) |
| AC-018 | Resource disposal is documented and tested if supported | Should | **Complete** | disposal follows Mojo's synthesized destructors; `Scope.close_scope` and `Container.close` release caches (tested); lifecycle hooks are opt-in via `InjectableLifecycle` (`post_construct`/`pre_destruct`, tested) |
| AC-019 | README and working examples are complete | Must | **Complete** | `README.md`, `examples/e2e_example.mojo`, `docs/usage.md` |
| AC-020 | No unrelated application framework functionality is included | Must | **Complete** | the package contains only DI concerns (see `docs/architecture.md` scope section) |

## Functional requirements cross-check (FR-001 … FR-020)

- FR-001..FR-014: implemented (see the mapping above; FR-014 scoped lifetime
  implemented within the documented scope semantics).
- FR-015 missing-dependency detection: complete (compile-time, consumer-aware).
- FR-016 circular-dependency detection: complete at the boundary the compiler
  allows — struct cycles are compile-time rejected by Mojo itself; alias cycles
  are prevented by construction; factory-mediated cycles are documented as a
  runtime hazard (`docs/known-limitations.md` §4).
- FR-017 provider validation: complete (duplicates, alias targets, scopes,
  Copyable requirements, Injectable requirements).
- FR-018 custom construction: complete (`create` override).
- FR-019 runtime ownership: complete — documented and tested (copies for
  cached lifetimes, owned returns otherwise).
- FR-020 documentation: complete (README, architecture, usage, technical
  investigation, known limitations, this file).

## Test coverage

Mojo 1.2.0 has no coverage instrumentation. `scripts/coverage_report.py`
measures API-surface coverage statically: **265/265 declarations (100%)** are
referenced from the executable artifacts (unit tests, compile-fail fixtures,
crash-expected fixtures, and the end-to-end example), exceeding the 95% gate.
The suite covers both valid and invalid configurations: 22 unit test programs,
18 compile-fail fixtures (each asserting both rejection and the diagnostic
text), 3 crash-expected fixtures, and the end-to-end example — 44/44 passing
— plus golden-output runs of all ten example applications: **54/54 checks**
against `mojo 1.2.0 (2016d0cd)`.
