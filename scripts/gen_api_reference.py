#!/usr/bin/env python3
"""mjdi API reference generator (P1-12).

Generates `docs/api-reference.md` with every public API organized into
the P1-12 categories (Getting Started, Everyday APIs, Providers,
Lifetimes, Registry Composition, Container, Scope, Lifecycle, Linear
Resources, Advanced APIs, Diagnostics, Tooling), with:

- a description (the curated metadata table below),
- the **actual source signature** — parsed from `mjdi/*.mojo`, so the
  documented signatures cannot drift from the declarations,
- the module the symbol lives in, trait bounds, ownership/lifetime
  notes, error behavior, and related APIs.

Run from the project root:

    python3 scripts/gen_api_reference.py [--check]

`--check` regenerates in memory and exits non-zero when the checked-in
reference is stale (the CI drift gate).
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / "mjdi"
OUTPUT = ROOT / "docs" / "api-reference.md"

MJDI_VERSION = "0.8.0"

# ===----------------------------------------------------------------------=== #
# Declaration extraction (source of truth: mjdi/*.mojo)
# ===----------------------------------------------------------------------=== #


def extract_declarations() -> dict[str, tuple[str, str]]:
    """Returns {symbol: (module, signature)} for every top-level
    declaration in mjdi/*.mojo (structs, traits, enums, functions) plus
    the public struct methods (Registry's registration family, the
    Container/Scope resolution and scope family) — the API reference
    curates and emits them like any other public declaration."""
    declarations: dict[str, tuple[str, str]] = {}
    for path in sorted(LIB.glob("*.mojo")):
        lines = path.read_text(encoding="utf-8").splitlines()
        module = path.stem
        index = 0
        while index < len(lines):
            line = lines[index]
            match = re.match(r"^(struct|trait|__enum|def)\s+(\w+)", line) or re.match(
                r"^    (def|fn)\s+(\w+)", line
            )
            if not match:
                index += 1
                continue
            kind, name = match.group(1), match.group(2)
            # A method's first line is always a one-liner opener OR spans
            # until the ':' body opener like top-level declarations; the
            # same collection logic applies. Skip decorators on methods.
            collected = [line]
            cursor = index + 1
            if line.rstrip().endswith(":"):
                cursor = index
            else:
                while cursor < len(lines):
                    candidate = lines[cursor]
                    collected.append(candidate)
                    if candidate.rstrip().endswith(":") and not candidate.rstrip().endswith("::"):
                        break
                    if candidate.startswith(("struct ", "trait ", "def ", "__enum ", "@", "    def ", "    fn ", "    @")):
                        # A new declaration started without a body opener
                        # (defensive): drop the last collected line.
                        collected.pop()
                        break
                    cursor += 1
            signature = "\n".join(collected).rstrip()
            signature = signature[:-1].rstrip() if signature.endswith(":") else signature
            declarations.setdefault(name, (module, signature))
            index = cursor + 1
    return declarations


# ===----------------------------------------------------------------------=== #
# The curated metadata: category, module anchor, description, notes
# ===----------------------------------------------------------------------=== #

CATEGORIES: list[tuple[str, list[dict]]] = [
    (
        "Getting started",
        [
            {
                "symbol": "Registry",
                "description": "The empty provider registry — the starting point of every composition. Registration methods return a new registry whose type encodes the accumulated provider set; nothing is mutated.",
                "notes": "Graph validation runs when a Container is constructed. See [Getting started](getting-started.md) and [Providers](providers.md).",
            },
            {
                "symbol": "Container",
                "description": "The runtime DI container specialized for the compile-time registry: type-based resolution, runtime value slots, scopes, runtime validation, tracing, statistics, and the re-entrancy guard.",
                "notes": "Generic parameters: `registry` (the provider chain), `traced` (P1-15, default False), `collect_stats` (P1-16, default False), `reentrancy_guard` (P1-20, default True). See [Container](#container).",
            },
            {
                "symbol": "Inject",
                "description": "The dependency marker: a struct field declared as `var repo: Inject[Repo]` marks a dependency mjdi resolves and populates automatically.",
                "notes": "`value()` aborts when read before resolution (MJDI-A001). See [Dependency declaration](dependency-declaration.md).",
            },
            {
                "symbol": "Injectable",
                "description": "The construction contract for automatically-wired types: default-construct, resolve every `Inject` field, run lifecycle hooks.",
                "notes": "Override `create` for custom construction. See [Injectable](injectable.md).",
            },
            {
                "symbol": "validate_registry",
                "description": "Validates a registry's whole dependency graph at compile time (missing providers, cycles, lifetime conflicts).",
                "notes": "Container construction runs this automatically; call it explicitly to trigger the same diagnostics earlier. See [Compile-time validation](compile-time-validation.md).",
            },
        ],
    ),
    (
        "Everyday APIs",
        [
            {
                "symbol": "with_scope",
                "description": "The lexical scope guard (P1-13): runs a body with a freshly created scope and guarantees `close_scope()` on normal completion and on every error path.",
                "notes": "The body is a thin capture-free function taking the scope by mutable reference and returning a `Movable` result, which `with_scope` forwards. See [Scope guard](scope-guard.md).",
            },
            {
                "symbol": "with_container",
                "description": "The container guard (P1-14): runs a body with the container and guarantees `close()` on both exit paths.",
                "notes": "See [Container guard](container-guard.md).",
            },
            {
                "symbol": "RuntimeValidation",
                "description": "The structured result of `validate_runtime()` (P1-07): a validity flag, a problem count, and a human-readable report.",
                "notes": "See [Runtime validation](runtime-validation.md).",
            },
        ],
    ),
    (
        "Providers",
        [
            {
                "symbol": "provider_kind",
                "description": "The provider category enum: `class_provider`, `value_provider`, `factory_provider`, `alias_provider`.",
                "notes": "Enums have no `__eq__` on the target compiler — compare `_get_enum_discriminant()`s. See [Providers](providers.md).",
            },
            {
                "symbol": "provider_origin",
                "description": "Records which registration method produced a descriptor (graph metadata; how `override*` registrations are recognized).",
                "notes": "See [Graph export](graph-export.md).",
            },
            {
                "symbol": "LinearProvider",
                "description": "The linear provider descriptor: participates in the registry chain with the linear lifetime (constructed per use).",
                "notes": "See [Linear services](linear-services.md).",
            },
        ],
    ),
    (
        "Lifetimes",
        [
            {
                "symbol": "provider_scope",
                "description": "The lifetime enum: `transient` (fresh per resolution), `singleton` (one canonical instance per resolving context), `scoped` (one per Scope).",
                "notes": "Cached lifetimes hand out copies — the provided type must be Copyable. See [Scopes and lifetimes](scopes-and-lifetimes.md).",
            },
        ],
    ),
    (
        "Registry composition",
        [
            {
                "symbol": "ProviderRegistry",
                "description": "One registered provider plus the rest of the registry — the chain node type every `register*`/`override*` call returns.",
                "notes": "See [Registry overrides](registry-overrides.md) for the `override` family.",
            },
        ],
    ),
    (
        "Scope",
        [
            {
                "symbol": "Scope",
                "description": "A logical resolution scope owning its own instance caches: scoped providers cache per scope; singletons resolved through a scope cache in it.",
                "notes": "Mirrors the Container's runtime-validation and observability surface (`value_inventory`, `missing_values`, `validate_runtime`, tracing, statistics, and its own re-entrancy tracking). See [Scopes and lifetimes](scopes-and-lifetimes.md) and [Scope guard](scope-guard.md).",
            },
        ],
    ),
    (
        "Container",
        [
            {
                "symbol": "CacheStats",
                "description": "Cache-statistics counters (P1-16): hits, misses, constructions, insertions, releases, factory runs, scope creations.",
                "notes": "Per-owner (container or scope); read with `stats_snapshot()`/`stats_report()`; `reset_stats()` clears. See [Cache statistics](cache-statistics.md).",
            },
            {
                "symbol": "DebugLog",
                "description": "The opt-in lifecycle-safety tracking log (P0-03): cache insertions and releases recorded by the `debug_tracking=True` specializations.",
                "notes": "Pull model like `TraceLog` (bounded, overflow-flagged); read through `debug_report()`/`debug_count()`. The MJDI-D001/D002 destructor diagnostics print rather than record (destructors cannot write into a surviving structure). See [Lifecycle safety diagnostics](lifecycle-safety-diagnostics.md).",
            },
        ],
    ),
    (
        "Lifecycle",
        [
            {
                "symbol": "InjectableLifecycle",
                "description": "The opt-in lifecycle contract: `post_construct` runs after mjdi finishes wiring an instance; `pre_destruct` runs before mjdi releases a cached canonical instance.",
                "notes": "Both methods are required (no trait defaults). See [Lifecycle hooks](lifecycle.md).",
            },
            {
                "symbol": "TraceEvent",
                "description": "One recorded lifecycle event (P1-15): `kind`, `service`, and `detail` strings in deterministic order.",
                "notes": "See [Lifecycle tracing](lifecycle-tracing.md).",
            },
            {
                "symbol": "TraceLog",
                "description": "The bounded, ordered trace-event log behind traced containers and scopes (`TraceLog[capacity]`, default 256 events, overflow flag).",
                "notes": "See [Lifecycle tracing](lifecycle-tracing.md).",
            },
        ],
    ),
    (
        "Linear resources",
        [
            {
                "symbol": "LinearService",
                "description": "The linear-service contract: construct in place through the resolver-taking constructor, consume through exactly one visitor, destroy explicitly.",
                "notes": "Linear services opt out of Movable/Deinitable; the value-returning resolve cannot apply. See [Linear services](linear-services.md).",
            },
            {
                "symbol": "mjdi_linear",
                "description": "The canonical linear annotation value — a comptime `LinearMarker` whose label is the literal `\"mjdi:linear\"`.",
                "notes": "Attach with `@__annotation(mjdi_linear)` above the struct.",
            },
            {
                "symbol": "is_linear",
                "description": "The compile-time query: true when `T` carries the `mjdi_linear` annotation.",
                "notes": "See [Linear services](linear-services.md).",
            },
            {
                "symbol": "ScopeGuard",
                "description": "Ownership guard for scopes (P1-13): move a scope in, resolve through the guard, close exactly once (explicitly or in `__deinit__`, which fires during error unwinding too).",
                "notes": "See [Scope guard](scope-guard.md).",
            },
            {
                "symbol": "ContainerGuard",
                "description": "Ownership guard for containers (P1-14): the container-level sibling of `ScopeGuard` with `close()` exactly once.",
                "notes": "See [Container guard](container-guard.md).",
            },
        ],
    ),
    (
        "Diagnostics",
        [
            {
                "symbol": "DependencyResolver",
                "description": "The public resolution capability trait implemented by `Container` and `Scope`.",
                "notes": "Custom construction overrides take `R: DependencyResolver`. See [Injectable](injectable.md).",
            },
        ],
    ),
    (
        "Tooling",
        [
            {
                "symbol": "graph_json",
                "description": "Exports a registry's dependency graph as deterministic, versioned JSON (schema `mjdi.graph/1`) — nodes (service, provider kind, registration source, effective lifetime, alias/linear/copyable flags, validity) and edges (consumer → dependency).",
                "notes": "The export never validates: invalid graphs export with problems marked. See [Graph export](graph-export.md).",
            },
            {
                "symbol": "graph_dot",
                "description": "Exports the same graph as Graphviz DOT with per-kind colors, dashed alias edges, hexagonal linear nodes, and red invalid borders.",
                "notes": "See [Graph export](graph-export.md).",
            },
            {
                "symbol": "explain_resolution",
                "description": "Explains how a service is resolved (P1-04): provider, effective lifetime, dependency chain, construction path, cache owner, scope requirement, copyability, validation status.",
                "notes": "See [Explain resolution](explain-resolution.md).",
            },
            {
                "symbol": "registry_summary",
                "description": "A one-line registry summary (`providers: N`) for reports.",
                "notes": "See [Graph export](graph-export.md).",
            },
        ],
    ),
    (
        "Advanced composition (P2)",
        [
            {
                "symbol": "register_keyed",
                "description": "Registers a class provider under a compile-time key type (P2-01): multiple implementations of one abstraction coexist as `(service, key)` pairs encoded in the registry type.",
                "notes": "Duplicate pairs are rejected at registration (MJDI-E004 keyed variant); `DefaultKey` is reserved (MJDI-E023). Resolve through `Inject[T, K]` / `Container.resolve[Keyed[T, K]]()`. See [Keyed and qualified registrations](keyed-registrations.md).",
            },
            {
                "symbol": "register_keyed_value",
                "description": "Registers a runtime value under a compile-time key: `set_value[Keyed[T, K]](Keyed[T, K](v))` supplies it before resolution.",
                "notes": "Same Copyable rules as `register_value`. See [Keyed and qualified registrations](keyed-registrations.md).",
            },
            {
                "symbol": "register_keyed_factory",
                "description": "Registers a factory under a compile-time key: `register_keyed_factory[T, K, factory, scope]()` — the factory runs like a `register_factory` provider.",
                "notes": "Same lifetime rules as `register_factory`. See [Keyed and qualified registrations](keyed-registrations.md).",
            },
            {
                "symbol": "Keyed",
                "description": "The keyed provider marker: `Keyed[T, K]` names the `(service, key)` pair for resolution (`Container.resolve[Keyed[Session, PrimaryKey]]()`) and value slot addressing.",
                "notes": "`K` is an ordinary empty marker struct — no strings, no runtime lookup. See [Keyed and qualified registrations](keyed-registrations.md).",
            },
            {
                "symbol": "DefaultKey",
                "description": "The reserved key for unkeyed registrations: `Inject[T]` is `Inject[T, DefaultKey]`, so pre-0.10.0 code keeps compiling unchanged.",
                "notes": "Registering explicitly under `DefaultKey` is rejected (MJDI-E023) — it stays the unkeyed lane. See [Keyed and qualified registrations](keyed-registrations.md).",
            },
            {
                "symbol": "All",
                "description": "The multi-binding field marker (P2-03): `var plugins: All[Plugin]` resolves EVERY provider registered for `Plugin`, in registration order, as a `List[Plugin]`.",
                "notes": "No providers yields an EMPTY collection (legitimate; inspect with `count_all[T]()`); elements require `Copyable` (MJDI-E028). See [Multi-bindings](multi-bindings.md).",
            },
            {
                "symbol": "count_all",
                "description": "Counts the providers registered for `T` without constructing any: the inspectable shape of a multi-binding.",
                "notes": "See [Multi-bindings](multi-bindings.md).",
            },
            {
                "symbol": "OptionalInject",
                "description": "The optional dependency marker (P2-04): `var db: OptionalInject[Database]` resolves to a present/absent wrapper — absence is a runtime `present() == False`, never a validation failure.",
                "notes": "A PRESENT optional constructs through its provider, so construction failures still propagate and cycles through optional dependencies are still detected. See [Optional dependencies](optional-dependencies.md).",
            },
            {
                "symbol": "ProviderDecorator",
                "description": "The decorator trait (P2-05): `resolution_started` / `resolution_succeeded` / `resolution_failed` hooks (all defaulting to no-ops) that wrap any supported provider via `register_decorated[...]`.",
                "notes": "Hooks receive the resolution context, so a decorator resolves its own dependencies like any consumer; the wrapped provider's kind, scope, and ownership rules are preserved. See [Provider decorators](provider-decorators.md).",
            },
            {
                "symbol": "register_decorated",
                "description": "Wraps a provider with one or more decorators: `register_decorated[T, decorator, scope]()` — cross-cutting concerns (metrics, tracing, retries) without touching the service.",
                "notes": "Failures propagate unchanged after the failure hook; the graph reports the wrapped registration. See [Provider decorators](provider-decorators.md).",
            },
            {
                "symbol": "Assisted",
                "description": "The assisted-parameter field marker (P2-07): `var connection: Assisted[ConnParam]` declares a field the CALLER supplies at construction time; every other field resolves through the validated graph.",
                "notes": "Read before population aborts (MJDI-A002). Construct via `container.assisted[T](param)`. See [Assisted injection](assisted-injection.md).",
            },
            {
                "symbol": "register_assisted",
                "description": "Registers an assisted factory: `register_assisted[T, P, factory]()` — the factory takes the caller-supplied parameter `P` plus whatever it resolves itself.",
                "notes": "Assisted services are transient by design (the factory runs per construction); `resolve[T]()` on an assisted service is rejected (MJDI-E026). See [Assisted injection](assisted-injection.md).",
            },
            {
                "symbol": "assisted",
                "description": "The assisted construction entry point: `container.assisted[T](param)` / `scope.assisted[T](param)` constructs `T` with the caller-supplied parameter.",
                "notes": "The capability behind `DependencyResolver.resolve_assisted` (default MJDI-R008). See [Assisted injection](assisted-injection.md).",
            },
            {
                "symbol": "add_provider",
                "description": "Composes a registry bundle (P2-08): `add_provider[H, R]()` attaches a reusable fragment (a generic function or a named comptime fragment) over any base registry.",
                "notes": "Collision policy is the ordinary duplicate rule (MJDI-E004); composition is type-level and immutable. See [Registry bundles](registry-bundles.md).",
            },
            {
                "symbol": "register_factory_with_deps",
                "description": "Declares a factory's dependency metadata (P2-12): `register_factory_with_deps[T, factory, D1, D2, D3, scope]()` names up to three dependency types the factory resolves, so the graph, validation, and `explain_resolution` see through the factory.",
                "notes": "An undeclared dependency is an unregistered provider at validation (MJDI-E024 factory-deps variant). See [Factory dependency metadata](factory-dependencies.md).",
            },
            {
                "symbol": "child_scope",
                "description": "Creates a child scope (P2-10): the child inherits COPIES of what the parent resolved and owns every copy outright — closing the parent never touches the child.",
                "notes": "Named scopes: `create_scope(\"request-42\")`. See [Child scopes](child-scopes.md).",
            },
        ],
    ),
]

# Package exports (importable from `mjdi`) — generated from __init__.mojo.
INIT_IMPORTS = [
    "Container",
    "Scope",
    "is_linear",
    "mjdi_linear",
    "validate_registry",
    "DependencyResolver",
    "explain_resolution",
    "graph_dot",
    "graph_json",
    "registry_summary",
    "ContainerGuard",
    "ScopeGuard",
    "with_container",
    "with_scope",
    "Inject",
    "Injectable",
    "resolve_dependencies",
    "InjectableLifecycle",
    "LinearProvider",
    "LinearService",
    "CacheStats",
    "DebugLog",
    "RuntimeValidation",
    "TraceEvent",
    "TraceLog",
    "provider_kind",
    "provider_origin",
    "provider_scope",
    "Registry",
    "add_provider",
    "Keyed",
    "DefaultKey",
    "All",
    "OptionalInject",
    "Assisted",
    "ProviderDecorator",
    "assert_missing_values",
    "assert_resolve_fails_with",
    "assert_stats_line",
    "assert_trace_count",
    "assert_trace_last",
    "assert_validate_runtime",
    "assert_value_inventory",
]

TESTING_SECTION = """## Testing helpers

*Source: `mjdi/testing.mojo` — import from `mjdi` directly.*

The assertion family for mjdi test suites (P1-08). Each helper is generic
over the container/scope specialization it asserts on. See
[Testing](testing.md) for the full guide and
`examples/testing_patterns` for runnable patterns.

```mojo snippet
from mjdi import (
    assert_missing_values,      # pins the missing-value report exactly
    assert_value_inventory,     # pins the value-provider inventory
    assert_validate_runtime,    # pins the startup-validation verdict
    assert_resolve_fails_with,  # expects a specific mjdi runtime diagnostic
    assert_trace_count,         # pins the lifecycle-trace event count
    assert_trace_last,          # pins the last recorded trace event
    assert_stats_line,          # pins cache-statistics fragments
)
```

Scope companions (`assert_trace_count_scope`, `assert_trace_last_scope`,
`assert_stats_line_scope`) mirror the trace/stat assertions for scopes.
"""

ADVANCED_NOTE = """## Advanced APIs

*Source: `mjdi/provider.mojo` and `mjdi/registry.mojo` — importable as
`from mjdi.provider import ...`.*

The library's internal vocabulary, exported for introspection and
testing (the mixed-providers example uses `ProviderQueryable` bounds for
its comptime report):

- `ProviderQueryable`, `ProviderChain`, `RuntimeChain` — the chain
  contracts (comptime queries, provider dispatch, runtime slot access).
- `ProviderSpec`, `ProviderContext`, `ProviderValidator`,
  `GraphRenderer`, `graph_render` — the descriptor, context, validation,
  and graph-rendering contracts.
- `ClassProvider`, `ValueProvider`, `FactoryProvider`, `AliasProvider` —
  the provider descriptors.
- `TypeChain`, `EmptyChain`, `ChainLike` — comptime type lists used by
  cycle detection.
- The `chain_*` free-function dispatch helpers (`chain_provides`,
  `chain_provide`, `chain_scope_of`, `chain_node_count`,
  `chain_service_index`, ...) — the safe cross-node evaluation pattern
  every chain walk routes through.
- `provider_origin_label`, `provider_kind_label`, `provider_scope_label`,
  `graph_bool`, `graph_separator` — the stable metadata labels the graph
  export and explain-resolution render.
"""


MJDI_LINEAR_SIGNATURE = """comptime mjdi_linear = LinearMarker()  # label: "mjdi:linear"

# Attach it above the struct definition:
#     @__annotation(mjdi_linear)
#     struct DbLease(LinearService):
#         ..."""


def render(declarations: dict[str, tuple[str, str]]) -> str:
    parts = [
        f"# API Reference\n",
        f"Complete reference for mjdi {MJDI_VERSION} on Mojo 1.2.0, "
        "organized by area (P1-12). **Signatures are generated from the "
        "source** (`scripts/gen_api_reference.py` parses `mjdi/*.mojo`), "
        "so the documented signatures cannot drift from the declarations; "
        "regenerate with `python3 scripts/gen_api_reference.py` (CI "
        "re-checks with `--check`). Behavior summaries link to the "
        "deep-dive pages. Everything under **Package exports** imports "
        f"from `mjdi` directly.",
        "",
        "## Package exports",
        "",
        "```mojo snippet",
        "from mjdi import (",
    ]
    for name in INIT_IMPORTS:
        parts.append(f"    {name},")
    parts.append(")")
    parts.append("```")
    parts.append("")
    parts.append(TESTING_SECTION)
    parts.append(ADVANCED_NOTE)
    parts.append("---")
    parts.append("")

    for category, symbols in CATEGORIES:
        parts.append(f"## {category}\n")
        for meta in symbols:
            name = meta["symbol"]
            module, signature = declarations.get(name, ("annotations", MJDI_LINEAR_SIGNATURE))
            parts.append(f"### `{name}`\n")
            parts.append(f"*Source: `mjdi/{module}.mojo`*\n")
            parts.append(meta["description"])
            parts.append("")
            # The signature is a fragment, not a compilable program — the
            # documentation quality gate requires the explicit tag.
            parts.append("```mojo snippet")
            parts.append(signature)
            parts.append("```")
            parts.append("")
            parts.append(meta["notes"])
            parts.append("")

    parts.append("---")
    parts.append("")
    parts.append(
        "*This page is generated: `python3 scripts/gen_api_reference.py` "
        "regenerates it from the library sources; `--check` verifies the "
        "checked-in copy is current.*"
    )
    parts.append("")
    return "\n".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser(prog="gen_api_reference")
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify the checked-in reference is current; exit 1 when stale",
    )
    args = parser.parse_args()

    declarations = extract_declarations()
    known = set(declarations) | {"mjdi_linear"}
    for _category, symbols in CATEGORIES:
        for meta in symbols:
            if meta["symbol"] not in known:
                print(
                    f"gen_api_reference: metadata references unknown symbol {meta['symbol']!r}",
                    file=sys.stderr,
                )
                return 2
    rendered = render(declarations)

    if args.check:
        current = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else ""
        if current != rendered:
            print(
                "gen_api_reference: docs/api-reference.md is stale — "
                "regenerate with `python3 scripts/gen_api_reference.py`",
                file=sys.stderr,
            )
            return 1
        print(f"api reference: current ({len(declarations)} declarations parsed)")
        return 0

    OUTPUT.write_text(rendered, encoding="utf-8")
    print(f"api reference: wrote docs/api-reference.md ({len(declarations)} declarations parsed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
