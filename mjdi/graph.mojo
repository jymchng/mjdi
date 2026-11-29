# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Dependency-graph introspection: export and explanation (P1-01 / P1-04).
#
# `graph_json[registry]()` — a deterministic, versioned, machine-readable
# export of the compile-time registry graph (nodes: service type, provider
# kind, registration source, effective lifetime, alias/linear/copyable
# flags, scope requirement, validation status; edges: consumer ->
# dependency with the dependency's provider kind, lifetime, and provided
# status).
#
# `graph_dot[registry]()` — the same graph as Graphviz DOT.
#
# `explain_resolution[registry, T]()` — a human-readable explanation of how
# `T` is resolved: selected provider, effective lifetime, dependency chain,
# construction path, cache ownership, scope requirement, copyability, and
# validation status. Every fact is derived from the same provider and
# lifetime metadata the export uses, so the explanation reflects actual
# resolution behavior (see `docs/explain-resolution.md`).
#
# All three walk the registry chain in registration order (oldest provider
# first), so output is byte-for-byte deterministic per registry type. The
# walk happens entirely at compile time — the result is a constant string
# with zero runtime cost. Because the current compiler rejects comptime
# variable reassignment, every fragment is assembled by pure comptime
# recursion over parameterized helpers (the same discipline the rest of
# mjdi uses for chain walks).
#
# Export does NOT validate: an invalid registry (missing providers,
# cycles) that would fail `Container` construction can still be exported —
# with the offending nodes and edges marked invalid — which is exactly what
# makes the graph viewer useful before writing the composition root.
#

from std.reflection import reflect

from .annotations import is_linear
from .errors import type_name
from .inject import ResolvableField, find_cycle_path
from .provider import (
    NoDep,
    chain_provides,
    chain_provides_any,
    chain_scope_of_any,
    chain_scope_of,
    EmptyChain,
    GraphRenderer,
    ProviderQueryable,
    graph_bool,
    graph_render,
    graph_separator,
    is_scoped_scope,
    is_singleton_scope,
    provider_kind,
    provider_kind_label,
    provider_origin,
    provider_origin_label,
    provider_scope,
    provider_scope_label,
)
from .registry import ProviderChain


# ===----------------------------------------------------------------------=== #
# Comptime fragment utilities
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _join_frags[a: String, b: String, fmt: graph_render]() -> String:
    """Joins two rendered fragments with the format separator.

    Empty fragments drop out, so separators never dangle.
    """
    comptime if a.byte_length() == 0:
        return String(comptime (b))
    comptime if b.byte_length() == 0:
        return String(comptime (a))
    return String(comptime (a + graph_separator[fmt]() + b))


# ===----------------------------------------------------------------------=== #
# The concrete graph renderer
# ===----------------------------------------------------------------------=== #


struct GraphDocRenderer(GraphRenderer):
    """The `GraphRenderer` implementation behind graph_json / graph_dot /
    explain_resolution.

    All methods are compile-time: given a fully concrete (service, kind,
    scope, origin, alias_target, chain, format) tuple they build the
    rendered fragment by pure comptime string assembly.
    """

    @staticmethod
    def render_node[
        service: AnyType,
        kind: provider_kind,
        scope: provider_scope,
        origin: provider_origin,
        alias_target: Movable & Deinitable,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        comptime name = type_name[service]()
        comptime effective = _effective_scope[service, kind, scope, alias_target, chain]()
        comptime lifetime = provider_scope_label[effective]()
        comptime problems = GraphDocRenderer.render_problems[service, kind, scope, alias_target, chain, fmt]()
        comptime valid = problems.byte_length() == 0
        comptime is_alias = kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant()

        comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
            comptime label = name + "|" + provider_kind_label[kind]() + "|" + lifetime
            comptime fill = _dot_fill[kind, effective]()
            comptime invalid_suffix = _dot_invalid_suffix[valid]()
            comptime style = _dot_style[is_alias]()
            comptime shape = _dot_shape[is_linear[service]()]()
            comptime out = (
                "  \"" + name + "\" [label=\"{" + label + "}\""
                + ", fillcolor=\"" + fill + "\""
                + invalid_suffix
                + style
                + shape
                + "];"
            )
            return String(comptime (out))

        comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
            comptime provider_line = _explain_provider_line[kind, service]()
            comptime alias_line = _explain_alias_binding[is_alias, alias_target]()
            comptime out = (
                "Service: " + name + "\n"
                + provider_line + "\n"
                + "Registration: " + provider_origin_label[origin]()
                + alias_line + "\n"
                + "Effective lifetime: " + lifetime
            )
            return String(comptime (out))

        # JSON node object.
        comptime alias_target_part = _alias_target_json[is_alias, alias_target]()
        comptime out = (
            "{\"service\":\"" + name + "\""
            + ",\"provider\":\"" + provider_kind_label[kind]() + "\""
            + ",\"registration\":\"" + provider_origin_label[origin]() + "\""
            + ",\"lifetime\":\"" + lifetime + "\""
            + ",\"alias\":" + graph_bool[is_alias]()
            + alias_target_part
            + ",\"linear\":" + graph_bool[is_linear[service]()]()
            + ",\"copyable\":" + graph_bool[conforms_to(service, Copyable)]()
            + ",\"scope_required\":" + graph_bool[is_scoped_scope[effective]()]()
            + ",\"valid\":" + graph_bool[valid]()
            + ",\"problems\":[" + problems + "]}"
        )
        return String(comptime (out))

    @staticmethod
    def render_dependencies[
        service: AnyType,
        kind: provider_kind,
        alias_target: Movable & Deinitable,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        comptime is_alias = kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant()
        comptime alias_edge = _alias_relation_edge[is_alias, service, alias_target, chain, fmt]()
        comptime field_edges = _deps_walk[service, chain, fmt, 0, reflect[service].field_count()]()
        return _join_frags[alias_edge, field_edges, fmt]()

    @staticmethod
    def render_factory_dependencies[
        service: AnyType,
        d1: AnyType,
        d2: AnyType,
        d3: AnyType,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        """Renders a factory provider's declared dependency edges
        (P2-12): one `service -> declared-dep` edge per non-`NoDep`
        slot, flagged so consumers can distinguish declared metadata
        from Inject-field edges."""
        comptime e1 = _declared_dep_edge[service, d1, chain, fmt]()
        comptime e2 = _declared_dep_edge[service, d2, chain, fmt]()
        comptime e3 = _declared_dep_edge[service, d3, chain, fmt]()
        comptime joined = _join_frags[e1, e2, fmt]()
        return _join_frags[joined, e3, fmt]()

    @staticmethod
    def render_problems[
        service: AnyType,
        kind: provider_kind,
        scope: provider_scope,
        alias_target: Movable & Deinitable,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        """The validation problems of one node (empty when valid).

        These are the same conditions `Container` construction rejects:
        missing providers, dependency cycles, singleton-depends-on-scoped
        conflicts, and alias problems (target missing, alias cycle).
        Exporting never fails compilation — an invalid registry reports its
        problems here instead (the viewer highlights them).
        """
        comptime is_alias = kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant()
        comptime alias_problems = _alias_problems[is_alias, service, alias_target, chain, fmt]()
        comptime field_problems = _field_problems[service, scope, chain, fmt, 0, reflect[service].field_count()]()
        comptime cycle_problem = _cycle_problem[service, chain, fmt]()
        comptime joined = _join_frags[alias_problems, field_problems, fmt]()
        return _join_frags[joined, cycle_problem, fmt]()


# ===----------------------------------------------------------------------=== #
# Node sub-fragments
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _effective_scope[
    service: AnyType,
    kind: provider_kind,
    scope: provider_scope,
    alias_target: Movable & Deinitable,
    chain: ProviderQueryable,
]() -> provider_scope:
    """The lifetime a resolution of `service` actually observes.

    For every non-alias kind this is the descriptor's own scope; for an
    alias it is the scope its target resolves to through `chain` — the
    same lookup `AliasProvider.resolve_scope` performs during resolution,
    so the export mirrors runtime behavior (including override
    shadowing, which also dispatches head-first through the chain).
    """
    comptime if kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant():
        return chain_scope_of[chain, alias_target]()
    return materialize[scope]()


@inline(.always)
def _alias_target_json[is_alias: Bool, alias_target: AnyType]() -> String:
    """The `alias_target` JSON field: the target's name, or null."""
    comptime if is_alias:
        return String(comptime (",\"alias_target\":\"" + type_name[alias_target]() + "\""))
    return String(",\"alias_target\":null")


@inline(.always)
def _dot_fill[kind: provider_kind, scope: provider_scope]() -> String:
    """The deterministic DOT fill color per provider kind and lifetime."""
    comptime if kind._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
        return String("#fff2cc")
    comptime if kind._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant():
        return String("#e1d5e7")
    comptime if kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant():
        return String("#ffe6cc")
    comptime if kind._get_enum_discriminant() == provider_kind.assisted_provider._get_enum_discriminant():
        return String("#e8f5e9")
    comptime if is_singleton_scope[scope]():
        return String("#dae8fc")
    comptime if is_scoped_scope[scope]():
        return String("#d5e8d4")
    return String("#f5f5f5")


@inline(.always)
def _dot_invalid_suffix[valid: Bool]() -> String:
    """The DOT invalid-node styling (red border) — empty when valid."""
    comptime if valid:
        return String("")
    return String(", color=\"#b85450\", penwidth=2")


@inline(.always)
def _dot_style[is_alias: Bool]() -> String:
    """The DOT node style: dashed border distinguishes aliases."""
    comptime if is_alias:
        return String(", style=\"rounded,filled,dashed\"")
    return String(", style=\"rounded,filled\"")


@inline(.always)
def _dot_shape[is_linear: Bool]() -> String:
    """The DOT node shape: hexagons distinguish linear services."""
    comptime if is_linear:
        return String(", shape=hexagon")
    return String("")


@inline(.always)
def _explain_provider_line[kind: provider_kind, service: AnyType]() -> String:
    """The `Provider:` explanation line, naming the descriptor struct."""
    comptime if is_linear[service]():
        return String("Provider: class (LinearProvider — linear service)")
    comptime if kind._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
        return String("Provider: value (ValueProvider)")
    comptime if kind._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant():
        return String("Provider: factory (FactoryProvider)")
    comptime if kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant():
        return String("Provider: alias (AliasProvider)")
    comptime if kind._get_enum_discriminant() == provider_kind.assisted_provider._get_enum_discriminant():
        return String("Provider: assisted (AssistedProvider)")
    return String("Provider: class (ClassProvider)")


@inline(.always)
def _explain_alias_binding[is_alias: Bool, alias_target: AnyType]() -> String:
    """The `Alias binding:` explanation line — empty for non-aliases."""
    comptime if is_alias:
        return String(comptime ("\nAlias binding: bound to " + type_name[alias_target]()))
    return String("")


# ===----------------------------------------------------------------------=== #
# Dependency-edge fragments
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _alias_relation_edge[
    is_alias: Bool,
    service: AnyType,
    alias_target: Movable & Deinitable,
    chain: ProviderQueryable,
    fmt: graph_render,
]() -> String:
    """The alias relation edge — empty for non-alias providers."""
    comptime if not is_alias:
        return String("")
    comptime name = type_name[service]()
    comptime target_name = type_name[alias_target]()
    comptime target_provided = chain.provides[alias_target]()
    comptime effective = chain_scope_of[chain, alias_target]()

    comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
        return String(comptime ("  \"" + name + "\" -> \"" + target_name + "\" [style=dashed];"))

    comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
        return String(
            comptime (
                "  " + name + " is bound to " + target_name
                + " (inherits its provider's lifetime: " + provider_scope_label[effective]() + ")"
            )
        )

    comptime out = (
        "{\"consumer\":\"" + name + "\""
        + ",\"dependency\":\"" + target_name + "\""
        + ",\"relation\":\"alias\""
        + ",\"lifetime\":\"" + provider_scope_label[effective]() + "\""
        + ",\"provided\":" + graph_bool[target_provided]()
        + "}"
    )
    return String(comptime (out))


@inline(.always)
def _declared_dep_edge[
    service: AnyType, D: AnyType, chain: ProviderQueryable, fmt: graph_render
]() -> String:
    """One declared factory-dependency edge (P2-12) — empty for `NoDep`.

    JSON edges carry `"relation":"declared"` (and a `provided` flag so an
    undeclared-registration problem is visible in the export); DOT edges
    are dotted with a `declared` label; explain lines name the
    dependency as a declared factory dependency with its lifetime.
    """
    comptime if D == NoDep:
        return String("")
    comptime name = type_name[service]()
    comptime dep = type_name[D]()
    comptime provided = chain_provides_any[chain, D]()
    comptime dep_scope = chain_scope_of_any[chain, D]()

    comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
        return String(comptime ("  \"" + name + "\" -> \"" + dep + "\" [style=dotted, label=\"declared\"];"))

    comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
        return String(comptime ("  " + dep + " — declared factory dependency, " + provider_scope_label[dep_scope]()))

    comptime out = (
        "{\"consumer\":\"" + name + "\""
        + ",\"dependency\":\"" + dep + "\""
        + ",\"relation\":\"declared\""
        + ",\"lifetime\":\"" + provider_scope_label[dep_scope]() + "\""
        + ",\"provided\":" + graph_bool[provided]()
        + "}"
    )
    return String(comptime (out))


@inline(.always)
def _deps_walk[service: AnyType, chain: ProviderQueryable, fmt: graph_render, i: Int, total: Int]() -> String:
    """Walks `service`'s fields from `i`, rendering each Inject edge."""
    comptime if i == total:
        return String("")
    comptime FT = reflect[service].field_at[i].T
    comptime if conforms_to(FT, ResolvableField):
        comptime edge = _field_edge[service, FT, chain, fmt]()
        comptime rest = _deps_walk[service, chain, fmt, i + 1, total]()
        return _join_frags[edge, rest, fmt]()
    return _deps_walk[service, chain, fmt, i + 1, total]()


@inline(.always)
def _field_edge[service: AnyType, FT: ResolvableField, chain: ProviderQueryable, fmt: graph_render]() -> String:
    """Renders one Inject-field edge in the requested format."""
    comptime name = type_name[service]()
    comptime dep = FT.dependency_type_name()
    comptime dep_scope = FT.dependency_scope_in[chain]()
    comptime dep_kind = FT.dependency_kind_in[chain]()
    comptime dep_provided = FT.is_provided_in[chain]()

    comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
        return String(comptime ("  \"" + name + "\" -> \"" + dep + "\";"))

    comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
        comptime line = (
            "  " + dep + " — " + provider_kind_label[dep_kind]() + ", " + provider_scope_label[dep_scope]()
        )
        comptime if dep_provided:
            return String(comptime (line + ", provided"))
        return String(comptime (line + ", MISSING PROVIDER"))

    comptime out = (
        "{\"consumer\":\"" + name + "\""
        + ",\"dependency\":\"" + dep + "\""
        + ",\"relation\":\"inject\""
        + ",\"lifetime\":\"" + provider_scope_label[dep_scope]() + "\""
        + ",\"provider\":\"" + provider_kind_label[dep_kind]() + "\""
        + ",\"provided\":" + graph_bool[dep_provided]()
        + "}"
    )
    return String(comptime (out))


# ===----------------------------------------------------------------------=== #
# Validation-problem fragments
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _problem_json[text: String]() -> String:
    """One problem as a quoted JSON list element."""
    return String(comptime ("\"" + text + "\""))


@inline(.always)
def _problem_explain[text: String]() -> String:
    """One problem as an explanation line."""
    return String(comptime ("  - " + text))


@inline(.always)
def _problem_for[text: String, fmt: graph_render]() -> String:
    """One problem rendered for the requested format."""
    comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
        return String("invalid")
    comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
        return _problem_explain[text]()
    return _problem_json[text]()


@inline(.always)
def _alias_problems[
    is_alias: Bool,
    service: AnyType,
    alias_target: Movable & Deinitable,
    chain: ProviderQueryable,
    fmt: graph_render,
]() -> String:
    """Alias problems: target not registered, alias chain cyclic."""
    comptime if not is_alias:
        return String("")
    comptime target_problem = _alias_target_problem[chain.provides[alias_target](), service, alias_target, fmt]()
    comptime alias_cycle = chain.alias_path_from[alias_target, 32]()
    comptime cycle_problem = _alias_cycle_problem[alias_cycle, fmt]()
    return _join_frags[target_problem, cycle_problem, fmt]()


@inline(.always)
def _alias_target_problem[
    target_provided: Bool, service: AnyType, alias_target: AnyType, fmt: graph_render
]() -> String:
    comptime if target_provided:
        return String("")
    comptime text = "alias target not registered: " + type_name[alias_target]()
    return _problem_for[text, fmt]()


@inline(.always)
def _alias_cycle_problem[alias_cycle: String, fmt: graph_render]() -> String:
    comptime if alias_cycle.byte_length() == 0:
        return String("")
    comptime text = "alias cycle: " + alias_cycle
    return _problem_for[text, fmt]()


@inline(.always)
def _field_problems[
    service: AnyType, scope: provider_scope, chain: ProviderQueryable, fmt: graph_render, i: Int, total: Int
]() -> String:
    """Walks `service`'s fields, collecting missing-dependency and
    lifetime-conflict problems (in field order)."""
    comptime if i == total:
        return String("")
    comptime FT = reflect[service].field_at[i].T
    comptime if conforms_to(FT, ResolvableField):
        comptime mine = _one_field_problems[service, FT, scope, chain, fmt]()
        comptime rest = _field_problems[service, scope, chain, fmt, i + 1, total]()
        return _join_frags[mine, rest, fmt]()
    return _field_problems[service, scope, chain, fmt, i + 1, total]()


@inline(.always)
def _one_field_problems[
    service: AnyType, FT: ResolvableField, scope: provider_scope, chain: ProviderQueryable, fmt: graph_render
]() -> String:
    """The problems contributed by a single Inject field."""
    comptime missing = _missing_dep_problem[FT.is_provided_in[chain](), FT, fmt]()
    comptime conflict = _scope_conflict_problem[is_singleton_scope[scope](), service, FT, chain, fmt]()
    return _join_frags[missing, conflict, fmt]()


@inline(.always)
def _missing_dep_problem[provided: Bool, FT: ResolvableField, fmt: graph_render]() -> String:
    comptime if provided:
        return String("")
    comptime text = "missing dependency: " + FT.dependency_type_name()
    return _problem_for[text, fmt]()


@inline(.always)
def _scope_conflict_problem[
    is_singleton: Bool,
    service: AnyType,
    FT: ResolvableField,
    chain: ProviderQueryable,
    fmt: graph_render,
]() -> String:
    comptime if not is_singleton:
        return String("")
    comptime dep_scope = FT.dependency_scope_in[chain]()
    comptime if not is_scoped_scope[dep_scope]():
        return String("")
    comptime text = (
        "lifetime conflict: singleton '" + type_name[service]()
        + "' depends on scoped '" + FT.dependency_type_name() + "'"
    )
    return _problem_for[text, fmt]()


@inline(.always)
def _cycle_problem[service: AnyType, chain: ProviderQueryable, fmt: graph_render]() -> String:
    """The dependency-cycle problem (empty when acyclic)."""
    comptime path = find_cycle_path[service, chain, EmptyChain]()
    comptime if path.byte_length() == 0:
        return String("")
    comptime text = "cycle: " + path
    return _problem_for[text, fmt]()


# ===----------------------------------------------------------------------=== #
# Public export API (P1-01)
# ===----------------------------------------------------------------------=== #


def graph_json[Q: ProviderChain]() -> String:
    """Exports the registry graph as deterministic JSON (schema
    `mjdi.graph/1`).

    Nodes identify the service type, provider kind, registration source,
    effective lifetime, alias/linear/copyable flags, scope requirement, and
    validation status of every registered provider, in registration order.
    Edges identify consumer, dependency, relation (`inject` or `alias`),
    the dependency's provider kind and lifetime, and whether it is
    provided. See `docs/graph-export.md` for the schema.

    The export never validates: an invalid registry is exported with the
    offending nodes and edges marked invalid instead of failing the build.
    """
    comptime nodes = Q.graph_nodes[Q, GraphDocRenderer, graph_render.json]()
    comptime edges = Q.graph_edges[Q, GraphDocRenderer, graph_render.json]()
    comptime out = (
        "{\n"
        "  \"schema\": \"mjdi.graph/1\",\n"
        "  \"nodes\": [" + nodes + "],\n"
        "  \"edges\": [" + edges + "]\n"
        "}"
    )
    return String(comptime (out))


def graph_dot[Q: ProviderChain]() -> String:
    """Exports the registry graph as Graphviz DOT (P1-01).

    Node fill colors distinguish provider kinds and lifetimes; invalid
    nodes get a red border; aliases render with dashed borders; linear
    services render as hexagons. Output is deterministic per registry type.
    """
    comptime nodes = Q.graph_nodes[Q, GraphDocRenderer, graph_render.dot]()
    comptime edges = Q.graph_edges[Q, GraphDocRenderer, graph_render.dot]()
    comptime out = (
        "digraph mjdi {\n"
        "  rankdir=LR;\n"
        "  node [shape=record, style=\"rounded,filled\", fontname=\"Helvetica\"];\n"
        + nodes
        + "\n"
        + edges
        + "\n"
        "}"
    )
    return String(comptime (out))


def registry_summary[Q: ProviderChain]() -> String:
    """A one-line registry summary for reports: `<N> providers`."""
    comptime out = "providers: " + String(Q.node_count())
    return String(comptime (out))


# ===----------------------------------------------------------------------=== #
# Explain resolution (P1-04)
# ===----------------------------------------------------------------------=== #


def explain_resolution[Q: ProviderChain, T: AnyType]() -> String:
    """Explains how `T` is resolved from a container for registry `Q`.

    The explanation includes the requested service, the selected provider,
    the provider kind, the effective lifetime, the dependency chain with
    each dependency's provider kind and lifetime, the construction path,
    the cache owner, whether a Scope is required (and why), the copyability
    requirement, and the validation status. Every fact is derived from the
    same provider and lifetime metadata the graph export uses — the same
    comptime chain lookups resolution dispatches through — so the
    explanation describes actual behavior.

    `T` must be registered in `Q`; otherwise compilation fails with the
    same missing-provider diagnostic `resolve` produces.
    """
    comptime if not Q.provides_any[T]():
        comptime assert False, _explain_missing_message[T]()
    comptime fragment = Q.explain_service[T, Q, GraphDocRenderer]()
    comptime derived = _explain_derived[Q, T]()
    comptime out = fragment + "\n" + derived
    return String(comptime (out))


@inline(.always)
def _explain_derived[Q: ProviderChain, T: AnyType]() -> String:
    """The explanation sections derived from provider/lifetime metadata."""
    comptime if conforms_to(T, Movable & Deinitable):
        return _explain_derived_movable[Q, T]()
    return _explain_derived_linear[Q, T]()


@inline(.always)
def _explain_derived_movable[Q: ProviderChain, T: Movable & Deinitable]() -> String:
    comptime kind = Q.kind_of[T]()
    comptime effective = Q.scope_of[T]()
    comptime construction = _explain_construction[kind, T]()
    comptime cache_owner = _explain_cache_owner[effective]()
    comptime scope_required = _explain_scope_required[effective]()
    comptime copyable = _explain_copyable[effective]()
    comptime out = (
        "Construction path:\n"
        + construction
        + "Cache owner: "
        + cache_owner
        + "Scope required: "
        + scope_required
        + "Copyable requirement: "
        + copyable
    )
    return String(comptime (out))


@inline(.always)
def _explain_derived_linear[Q: ProviderChain, T: AnyType]() -> String:
    comptime out = (
        "Construction path:\n"
        "  LinearService.__init__(resolver): construct in place -> populate Inject fields -> single visitor use -> destroy\n"
        "Cache owner: none — a linear service is never cached; it is constructed per use and destroyed explicitly\n"
        "Scope required: no\n"
        "Copyable requirement: no — linear services cannot be copied or moved by contract\n"
    )
    return String(comptime (out))


@inline(.always)
def _explain_construction[kind: provider_kind, T: AnyType]() -> String:
    comptime if kind._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
        return String(
            "  the runtime value slot (container.set_value[T](value)); a copy is handed out per resolution\n"
        )
    comptime if kind._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant():
        return String(
            "  the registered factory function runs once per resolution (transient) or once per owning context (singleton/scoped)\n"
        )
    comptime if kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant():
        return String(
            "  constructed through the alias source's own Injectable contract, cached under the lifetime bound to the alias target's provider\n"
        )
    comptime if is_linear[T]():
        return String(
            "  LinearService.__init__(resolver): construct in place -> populate Inject fields -> single visitor use -> destroy\n"
        )
    return String(
        "  Injectable.create: default-construct -> resolve Inject fields in declaration order -> post_construct (when declared) -> return or cache\n"
    )


@inline(.always)
def _explain_cache_owner[effective: provider_scope]() -> String:
    comptime if is_singleton_scope[effective]():
        return String(
            "the resolving context — the Container, or the Scope it was resolved through (a singleton resolved inside a scope caches in that scope)\n"
        )
    comptime if is_scoped_scope[effective]():
        return String("the owning Scope\n")
    return String("none — instances are owned by the consumer\n")


@inline(.always)
def _explain_scope_required[effective: provider_scope]() -> String:
    comptime if is_scoped_scope[effective]():
        return String(
            "yes — resolving directly from the container is rejected at runtime with the scoped diagnostic; obtain one with container.create_scope()\n"
        )
    return String("no\n")


@inline(.always)
def _explain_copyable[effective: provider_scope]() -> String:
    comptime if is_singleton_scope[effective]() or is_scoped_scope[effective]():
        return String("yes — consumers receive copies of the cached canonical instance\n")
    return String("no — instances move directly to the consumer\n")


@inline(.always)
def _explain_missing_message[T: AnyType]() -> String:
    """The explain_resolution-of-unregistered-service diagnostic.

    Stable diagnostic ID: MJDI-E020 (see diagnostics/catalog.json).
    """
    comptime head = "mjdi: explain_resolution requires '"
    comptime tail = (
        "' to be registered in this registry. Register it (or explain a "
        "registered service) before asking for an explanation."
        " [diagnostic MJDI-E020]"
    )
    return String(comptime (head + type_name[T]() + tail))
