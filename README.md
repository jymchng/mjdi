# mjdi

A compile-time-first dependency injection library for
[Mojo](https://www.modular.com/mojo) — declare dependencies through types,
register providers at compile time, validate the dependency graph before any
application code runs, and resolve instances from a specialized container.

mjdi is a DI library, not an application framework. It has no opinions about
HTTP, configuration, logging, or application structure — beyond object
construction, instance caching, and the opt-in `InjectableLifecycle`
construction/release hooks.

- Target compiler: **Mojo 1.2.0** (tested against `mojo 1.2.0 (2016d0cd)`)
- Test suite: **114/114 checks** (the authoritative inventory, `tests/INVENTORY.md`; 52 unit
  + 33 compile-fail + 4 crash-expected + 2 strengthening + 4 templates + 1 python tooling
  + 1 end-to-end + 17 golden examples) and 100% API-surface coverage (814/814 library,
  166/166 example) on the verified platform
- License: MIT
- Status: v0.10.0 (v0.1.0 initial library release; v0.2.0 added the examples
  directory with 10 tested example applications; v0.3.0 added the complete
  documentation set; v0.4.0 added the `use_*` third-party registration
  family and cached factory scopes; v0.5.0 added the documentation website
  with an MCP endpoint; v0.6.0 added linear services via
  `@__annotation(mjdi_linear)`; v0.7.0 added the `InjectableLifecycle`
  trait with `post_construct`/`pre_destruct` hooks and `Container.close()`;
  v0.8.0 delivered the full P1 enhancement set — graph
  export/diff/visualization and explain-resolution, the `override` family,
  runtime validation, the `with_scope`/`with_container` guards, lifecycle
  tracing, cache statistics, the re-entrancy guard, the benchmark suite,
  four composition-root templates, the diagnostic catalog with IDE
  integration, and the generated API reference; v0.9.0 delivered the full
  P0 hardening set — the release manifest and metadata gates, the compiler
  compatibility matrix, lifecycle safety diagnostics, pinned close/failure
  semantics, stable diagnostic IDs, the authoritative test inventory,
  consistent runtime errors, and the alias/scope semantic contracts;
  v0.10.0 delivered the full P2 set — keyed/qualified registrations,
  multi-bindings, optional dependencies, provider decorators, assisted
  injection, registry bundles, conditional provider selection, named and
  child scopes, declared factory dependency metadata, and the ecosystem
  set (playground, MCP tools, docs quality gates, migration guide,
  distribution, security posture))

## What it looks like

```mojo
from mjdi import Container, Injectable, Inject, Registry

struct UserRepository(Injectable):
    def find_by_id(self, user_id: Int) -> String:
        return String("User-") + String(user_id)

struct Logger(Injectable):
    def info(self, message: String) -> String:
        return String("[info] ") + message

struct UserService(Injectable):
    var repository: Inject[UserRepository]
    var logger: Inject[Logger]

    def get_user(self, user_id: Int) -> String:
        return self.logger.value().info(self.repository.value().find_by_id(user_id))

def main() raises:
    # Compile-time registration: the provider set is encoded in the type.
    comptime app_registry = (
        Registry()
        .register[UserRepository]()
        .register[Logger]()
        .register[UserService]()
    )

    # The container is specialized for that registry; the dependency graph
    # has already been validated (missing providers, cycles, lifetimes).
    var app = Container[type_of(app_registry)]()

    # Type-based resolution; dependencies are wired automatically.
    var service = app.resolve[UserService]()
    print(service.get_user(42))  # [info] User-42
```

Run it: `mojo run -I . examples/e2e_example.mojo` (from the project root).

## Examples

The [`examples/`](examples/) directory ships **17 runnable example
applications** — one per mjdi capability (wiring, value/factory/alias
providers, singleton/scoped/transient lifetimes, custom construction, a
layered app, a mixed-providers capstone, the linear-resources showcase,
the testing-patterns catalog, keyed providers, multi-binding plugin
pipelines, assisted reports, scope hierarchies, and bundled modules) —
each with a dedicated test file, golden-output verification in the test
runner, and a static coverage gate at 95%. See
[`examples/README.md`](examples/README.md) for the catalog, and
[`templates/`](templates/README.md) for the four composition-root
starter templates.

## What it is not

mjdi does **not** provide HTTP servers, routing, controllers, application
modules, middleware, request pipelines, ORM features, configuration
frameworks, event buses, or plugin systems. See `docs/architecture.md` for
the scope boundary and `docs/known-limitations.md` for the constraints the
current Mojo compiler imposes.

## Installation

mjdi is a source package. Copy the `mjdi/` directory into your project (or
add this repository as a dependency) and import it with the package
directory on Mojo's import path:

```sh
mojo run -I . your_program.mojo
```

A precompiled package can be produced with:

```sh
mojo precompile mjdi -o mjdi.mojoc
```

The output file name **is** the import name: write it as `mjdi.mojoc`, never `mjdi-0.10.0.mojoc`
(that would only import as `mjdi-0.10.0`). Releases attach a ready-made `mjdi.mojoc`; see
[Package distribution](docs/distribution.md#4-the-precompiled-mjdimojoc-release-asset).

## Provider kinds

| Kind | Registration | Notes |
|------|--------------|-------|
| Class provider | `.register[T]()` | Constructs `T` through its `Injectable` contract; default lifetime is transient. |
| Singleton | `.register[T, provider_scope.singleton]()` | One canonical construction per container; consumers receive copies (Mojo value semantics); `T` must be `Copyable`. |
| Scoped | `.register[T, provider_scope.scoped]()` | One canonical construction per `Scope`; consumers receive copies; `T` must be `Copyable`; resolving from the container is rejected. |
| Value provider | `.register_value[T]()` + `container.set_value[T](v)` | Type-level registration records the kind; the runtime value is supplied per container; `T` must be `Copyable`. |
| Factory provider | `.register_factory[T, make_t]()` | The factory runs at runtime — once per resolution by default; `provider_scope.singleton` / `.scoped` cache the product per owning context (requires `T` to be `Copyable`). |
| Third-party (use family) | `.use_value[T]()`, `.use_provider[T, make_t]()` | The value/factory machinery spelled for types you do not own and cannot conform to `Injectable`; see [`docs/third-party.md`](docs/third-party.md). |
| Alias | `.register_alias[From, To]()` | Binds `From` to the provider registered for `To`; `To` must be a class provider. See `docs/usage.md` for the exact semantics under Mojo's value type system. |
| Lifecycle hooks | conform to `InjectableLifecycle` + `app.close()` / `scope.close_scope()` | `post_construct` runs after mjdi wires an instance; `pre_destruct` runs before mjdi releases a cached canonical instance. Both hooks are required by the trait. See [`docs/lifecycle.md`](docs/lifecycle.md). |
| Typed overrides | `.override[T]()`, `.override_value[T]()`, `.override_factory[T, ...]` | Replace the active provider for an already-registered service — the test-registry derivation pattern. Compile-time invalid-override detection included. See [`docs/registry-overrides.md`](docs/registry-overrides.md). |
| Runtime validation | `container.validate_runtime()`, `value_inventory()`, `missing_values()` | Startup checks that never construct a service or run a factory. See [`docs/runtime-validation.md`](docs/runtime-validation.md). |
| Lexical guards | `with_scope(...)`, `with_container(...)`, `ScopeGuard`, `ContainerGuard` | Close scopes/containers exactly once on normal completion and every error path (RAII: destructors run during unwinding). See [`docs/scope-guard.md`](docs/scope-guard.md). |
| Observability | `Container[reg, traced, collect_stats]` | Opt-in lifecycle tracing and cache statistics, compiled away when disabled. See [`docs/lifecycle-tracing.md`](docs/lifecycle-tracing.md) and [`docs/cache-statistics.md`](docs/cache-statistics.md). |
| Graph tooling | `graph_json`, `graph_dot`, `explain_resolution` + the website viewer and the diff utility | Deterministic `mjdi.graph/1` exports, the interactive viewer, before/after diffing with CI exit codes, and per-service resolution explanations. See [`docs/graph-export.md`](docs/graph-export.md). |
| Linear service | `.register[T]()` linear overload + `container.resolve[T](visitor)` | For types annotated `@__annotation(mjdi_linear)` and conforming to `LinearService`: the linear overload is selected by the `LinearService` trait bound (disjoint from the regular overload via its `where` clause); constructed in place through the resolver-taking constructor, lent to exactly one visitor, destroyed explicitly right after the visitor returns (and on the error path). Cannot be cached, copied, or resolved by value — the compiler enforces it. See [`docs/linear-services.md`](docs/linear-services.md). |
| Keyed / qualified | `.register_keyed[T, K]()`, `.register_keyed_value[T, K]()`, `.register_keyed_factory[...]` + `Inject[T, K]` / `resolve[Keyed[T, K]]()` | Multiple implementations of one abstraction under compile-time key types; `DefaultKey` is reserved for unkeyed registrations; every lifetime supported. See [`docs/keyed-registrations.md`](docs/keyed-registrations.md). |
| Multi-binding | `.register[T]()` / `.register_keyed[T, K]()` on many types + `All[T]` field | Resolve every implementation of `T` in registration order as a `List[T]`; empty abstractions yield empty collections; elements must be `Copyable`. See [`docs/multi-bindings.md`](docs/multi-bindings.md). |
| Optional | `OptionalInject[T]` / `OptionalInject[T, K]` field | Absence is a runtime `present() == False`, never a validation failure; present optionals construct through their provider (failures propagate). See [`docs/optional-dependencies.md`](docs/optional-dependencies.md). |
| Provider decorator | `.register_decorated[T, D]()`, `.register_decorated_factory[...]` with a `ProviderDecorator` | Cross-cutting behavior around a provider's resolution (metrics/tracing hooks) that preserves kind, scope, and ownership. See [`docs/provider-decorators.md`](docs/provider-decorators.md). |
| Assisted injection | `.register_assisted[T, P, factory]()` + `Assisted[P]` field + `container.assisted[T](param)` | Runtime construction parameters stay explicit; `Inject` fields remain compile-time validated. See [`docs/assisted-injection.md`](docs/assisted-injection.md). |
| Registry bundles | `add_provider[H, R]()` over any base (generic functions or comptime fragments) | Reusable, type-level, immutable registry fragments with the ordinary duplicate rule. See [`docs/registry-bundles.md`](docs/registry-bundles.md). |
| Factory dependencies | `.register_factory_with_deps[T, factory, D1, D2, D3, scope]()` | Declared factory dependencies join compile-time graph/lifetime/cycle validation and appear in graph exports. See [`docs/factory-dependencies.md`](docs/factory-dependencies.md). |
| Named / child scopes | `create_scope(name)`, `scope.child_scope()`, `scope_name()` | Names are diagnostics/tracing metadata; child scopes copy-inherit the parent's caches and own their cache afterwards. See [`docs/child-scopes.md`](docs/child-scopes.md). |

## Documentation

Start with the [documentation index](docs/index.md), which organizes all
44 documents with role-based reading paths. The set:

**Getting started**

- [`docs/getting-started.md`](docs/getting-started.md) — install Mojo, add
  mjdi, first wired program, daily commands.
- [`docs/tutorial.md`](docs/tutorial.md) — build a complete application step
  by step; every code block and output verified on Mojo 1.2.0.
- [`docs/core-concepts.md`](docs/core-concepts.md) — vocabulary and the
  compile-time-first mental model.

**Everyday use**

- [`docs/usage.md`](docs/usage.md) — the concise practical guide.
- [`docs/providers.md`](docs/providers.md) — class, value, factory, and
  alias providers in depth.
- [`docs/third-party.md`](docs/third-party.md) — the `use_*` family for
  third-party structures you cannot conform to `Injectable`.
- [`docs/scopes-and-lifetimes.md`](docs/scopes-and-lifetimes.md) —
  transient/singleton/scoped semantics, `Scope` API, value mirroring.
- [`docs/dependency-declaration.md`](docs/dependency-declaration.md) —
  `Inject[T]`, `value()`, `cloned()`, the immutable-reference rule.
- [`docs/linear-services.md`](docs/linear-services.md) — the linear-service
  guide: `@__annotation(mjdi_linear)`, the `register`/`resolve`
  overloads (trait bounds + where clauses), explicit `destroy`.
- [`docs/linear-patterns.md`](docs/linear-patterns.md) — linear resource
  patterns (transactions, leases, locks) and the destruction
  diagnostics matrix.
- [`docs/runtime-validation.md`](docs/runtime-validation.md) — the value
  inventory and `validate_runtime()` startup checks.
- [`docs/registry-overrides.md`](docs/registry-overrides.md) — the
  `override` family for typed test composition.
- [`docs/scope-guard.md`](docs/scope-guard.md) /
  [`docs/container-guard.md`](docs/container-guard.md) — the lexical
  guards.
- [`docs/lifecycle-tracing.md`](docs/lifecycle-tracing.md) /
  [`docs/cache-statistics.md`](docs/cache-statistics.md) — opt-in
  observability.
- [`docs/graph-export.md`](docs/graph-export.md) /
  [`docs/graph-visualization.md`](docs/graph-visualization.md) /
  [`docs/graph-diff.md`](docs/graph-diff.md) /
  [`docs/explain-resolution.md`](docs/explain-resolution.md) — the graph
  intelligence set.
- [`docs/composition-roots.md`](docs/composition-roots.md) — the starter
  templates.
- [`docs/construction-ordering.md`](docs/construction-ordering.md) /
  [`docs/concurrency.md`](docs/concurrency.md) /
  [`docs/reentrancy.md`](docs/reentrancy.md) — the runtime contracts.
- [`docs/performance.md`](docs/performance.md) — the benchmark suite and
  recorded results.
- [`docs/ide-integration.md`](docs/ide-integration.md) — the diagnostic
  catalog, schema, and editor integration starter.
- [`docs/injectable.md`](docs/injectable.md) — the construction contract
  and overriding `create`.
- [`docs/lifecycle.md`](docs/lifecycle.md) — the `InjectableLifecycle`
  hooks: `post_construct` after wiring, `pre_destruct` at explicit
  release (`Container.close()`, `Scope.close_scope()`).
- [`docs/patterns.md`](docs/patterns.md) — composition roots, configuration,
  shared state, anti-patterns.
- [`docs/faq.md`](docs/faq.md) — quick answers.

**Correctness and errors**

- [`docs/compile-time-validation.md`](docs/compile-time-validation.md) —
  what is rejected before your program runs, and the detection boundaries.
- [`docs/diagnostics.md`](docs/diagnostics.md) — every diagnostic with exact
  message text and fixes.
- [`docs/ownership-and-memory.md`](docs/ownership-and-memory.md) — who owns
  what, `Copyable`, destruction, disposal policy.

**Reference and internals**

- [`docs/api-reference.md`](docs/api-reference.md) — every public symbol.
- [`docs/examples-guide.md`](docs/examples-guide.md) — the ten examples.
- [`docs/testing.md`](docs/testing.md) — the suite, fixtures, golden
  outputs, coverage methodology.
- [`docs/architecture.md`](docs/architecture.md) — components, design
  rationale.
- [`docs/technical-investigation.md`](docs/technical-investigation.md) — the
  compiler-feature verification matrix.
- [`docs/known-limitations.md`](docs/known-limitations.md) — compiler
  constraints and every PRD deviation.
- [`docs/acceptance-criteria.md`](docs/acceptance-criteria.md) — requirement
  status.
- [`docs/changelog.md`](docs/changelog.md) — release history.
- [`docs/mcp-server.md`](docs/mcp-server.md) — the website's MCP endpoint.

**Website and MCP**

The repository ships `website/`, a [Next.js](https://nextjs.org) application
that publishes the documentation set and exposes it to AI agents:

- The docs live at **versioned URLs** — `/docs/0.9.0/getting-started`,
  `/docs/0.6.0/providers`, `/docs/0.5.0/providers` — where the latest release renders `docs/*.md`
  straight from this repository at request time and older releases are
  served as frozen snapshots. `/docs` redirects to the latest version;
  legacy unversioned links keep working. See
  [`docs/docs-website.md`](docs/docs-website.md).
- Every page is **copyable as markdown**: a copy button on each page, plus
  raw endpoints (`/api/docs/<version>/<page>.md`, a full-version bundle, and
  `/llms.txt`) serving the same bytes the rendered pages are built from
  (sidebar navigation, full-text search, dark mode, per-page table of
  contents).
- The `/api/mcp` route is an MCP endpoint (Streamable HTTP, JSON-RPC 2.0)
  exposing the docs as nine version-aware tools and versioned resources
  (`mjdi://docs/<version>/<slug>`); see
  [`docs/mcp-server.md`](docs/mcp-server.md) and the website landing page's
  interactive playground.
- The **interactive graph viewer** (`/graph-viewer`) renders real
  `mjdi.graph/1` exports with zoom, search, filtering, cycle highlighting,
  and SVG/PNG/DOT export — see
  [`docs/graph-visualization.md`](docs/graph-visualization.md).
- Stack: Next.js 16, TypeScript, Tailwind CSS 4, shadcn/ui, TanStack Query,
  ESLint, Prettier, Husky. See [`website/README.md`](website/README.md).

## Development

```sh
# Run the whole suite (unit + compile-fail + crash-expected + examples +
# templates + the python tooling checks):
scripts/run_tests.sh

# Static API-surface coverage report (gate: >= 95%):
python3 scripts/coverage_report.py

# Example-application coverage report (gate: >= 95%):
python3 scripts/example_coverage.py

# Compiler-backed experiments (the POC history):
for e in experiments/exp*.mojo; do mojo run -I . "$e"; done

# Graph export fixtures (regenerate; CI verifies currency):
scripts/export_graph_fixtures.sh

# Graph diff (CI guard against unintended architecture drift):
python3 scripts/graph_diff.py tests/fixtures/graph_before.json tests/fixtures/graph_after.json

# Diagnostic catalog + generated API reference (CI re-checks):
python3 scripts/gen_diagnostics.py
python3 scripts/gen_api_reference.py

# Benchmarks (median of 3 runs + compile-time validation timing):
scripts/run_benchmarks.sh
```

The test suite requires no external dependencies beyond the Mojo toolchain.

## Continuous integration and deployment

The repository ships GitHub workflows under `.github/workflows/`:

- **`ci.yml`** — on every push/PR: release-metadata check, the full test suite and both coverage
  gates on Linux x64, Linux ARM64 and macOS ARM64 (the platforms the Mojo SDK is published for),
  a **precompile job** that builds `mjdi.mojoc` and runs an example using only that file, the
  benchmarks, and the website lint/build. The toolchain comes from `mojoproject.toml` via pixi.
- **`release.yml`** — on a `v*` tag (e.g. `v0.10.0`): validates the tag and runs the full suite,
  precompiles `mjdi.mojoc` once, smoke-tests that file on Linux x64/ARM64 and macOS ARM64, then
  publishes a GitHub Release with `mjdi.mojoc`, a tarball, the source zip, an SBOM and one
  `SHA256SUMS`, using the changelog section as the notes. Run it from the Actions tab on a branch
  for a dry run that publishes nothing.
- **`website-pages.yml`** — builds the documentation website as a static export; the GitHub Pages
  deploy runs only when the repository variable `PAGES_ENABLED` is `true` (production is on Netlify).

The website itself has three deployment targets documented in
[`website/README.md`](website/README.md): Netlify (`website/netlify.toml`,
full Next.js server including `/api/mcp`), any bare-metal server
(`website/Dockerfile`, a standalone-output container), and GitHub Pages
(`website-pages.yml`, static docs export without the server endpoints).

```sh
# Website (from mjdi/website; requires bun):
bun install && bun run dev    # docs site + MCP endpoint on :3000
bun run lint                  # ESLint
bun run format                # Prettier
```

## Repository guide

- [`AGENTS.md`](AGENTS.md) — guidance for AI coding agents: design
  invariants, verified compiler facts, commands, and the change process.
- [`CLAUDE.md`](CLAUDE.md) — Claude-specific notes and the verification loop.
- [`OWNERS.md`](OWNERS.md) — ownership and review model.
- [`CHANGELOG.md`](CHANGELOG.md) — release history (canonical changelog).
- [`llms.txt`](llms.txt) — curated link index of the documentation for
  LLM consumption; [`llms-full.txt`](llms-full.txt) is the full
  concatenation.
- [`website/`](website/README.md) — the Next.js documentation site and the
  `/api/mcp` MCP endpoint.
- [`LICENSE`](LICENSE) — MIT.
