# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Provider abstractions: scopes, provider kinds, descriptors, and the
# context contracts that descriptors use to obtain dependencies.
#
# This module depends only on `errors`, `annotations`, `injectable`, and
# `lifecycle`, so the descriptor types form the stable vocabulary shared by
# the registry, the dependency graph, and the runtime container.
#
# Provider descriptors are compile-time value types. Each descriptor records
# *what* it provides (`Self.T`) and *how* it supplies it (`supply_as`).
# Runtime state (value slots and singleton caches) lives in descriptor
# instances owned by the container's registry chain.
#
# v0.8.0 additions:
# - `provider_origin` — records which registration method produced a
#   descriptor (graph metadata; also how override descriptors are
#   recognized).
# - `GraphRenderer` + `graph_render` — the compile-time contract through
#   which the graph-introspection layer (mjdi/graph.mojo) renders nodes,
#   edges, and problems for every descriptor without import cycles.
# - `ProviderContext.note_factory_run` — an optional observability hook
#   factory providers invoke before running a factory (tracing/stats).
#

from std.os import abort
from std.builtin.rebind import rebind_var
from std.collections import List

from .annotations import is_linear
from .injectable import Injectable
from .errors import (
    duplicate_provider_message,
    not_copyable_message,
    scoped_from_container_message,
    type_name,
    value_not_provided_message,
    override_missing_target_message,
    factory_failure_message,
    optional_unsupported_message,
    multi_unsupported_message,
    assisted_context_unsupported_message,
)
from .lifecycle import InjectableLifecycle


# ===----------------------------------------------------------------------=== #
# Scope and kind
# ===----------------------------------------------------------------------=== #


__enum provider_scope:
    """Lifetime of the instances a provider hands out.

    - `transient`: a new instance on every resolution.
    - `singleton`: one canonical instance per resolver context; consumers
      receive copies of it.
    - `scoped`: one canonical instance per logical scope (a unit of work
      owned by a `Scope` value); consumers receive copies of it.
    """
    case transient
    case singleton
    case scoped


__enum provider_kind:
    """The category a registered provider belongs to."""
    case class_provider
    case value_provider
    case factory_provider
    case alias_provider
    case assisted_provider


__enum provider_origin:
    """Which registration method produced a descriptor (graph metadata).

    The origin is recorded so graph export can report the registration
    source of every node (`docs/graph-export.md`), and so override
    registrations (`override`, `override_value`, `override_factory`) are
    recognizable at validation time: an override descriptor skips the
    duplicate-provider check and instead asserts that the service it
    replaces really was registered before it.
    """
    case register
    case register_value
    case use_value
    case register_factory
    case use_provider
    case register_alias
    case register_linear
    case override_class
    case override_value
    case override_factory
    case register_keyed_class
    case register_keyed_value
    case register_keyed_factory
    case decorate
    case register_assisted


struct NoDep:
    """The sentinel for an undeclared factory dependency (P2-12).

    `register_factory_with_deps` declares up to three dependency types;
    trailing slots stay `NoDep`. `NoDep` is deliberately never a real
    dependency type: it declares no fields and registers nothing.
    """
    pass


@inline(.always)
def is_declared_dep[D: AnyType]() -> Bool:
    """True when `D` is a real declared factory dependency."""
    comptime if D == NoDep:
        return False
    return True


__enum graph_render:
    """The output format a graph rendering request targets.

    `json` — machine-readable export (`graph_json`), `dot` — Graphviz DOT
    export (`graph_dot`), `explain` — human-readable explanation lines
    (`explain_resolution`). Renderers branch on this at compile time, so
    one walk serves every format.
    """
    case json
    case dot
    case explain


@inline(.always)
def is_singleton_scope[scope: provider_scope]() -> Bool:
    """True when `scope` is the singleton lifetime."""
    return comptime (scope._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant())


@inline(.always)
def is_scoped_scope[scope: provider_scope]() -> Bool:
    """True when `scope` is the scoped lifetime."""
    return comptime (scope._get_enum_discriminant() == provider_scope.scoped._get_enum_discriminant())


@inline(.always)
def provider_scope_label[scope: provider_scope]() -> String:
    """The stable text label of a lifetime (`transient`/`singleton`/`scoped`)."""
    comptime if is_singleton_scope[scope]():
        return String("singleton")
    comptime if is_scoped_scope[scope]():
        return String("scoped")
    return String("transient")


@inline(.always)
def provider_kind_label[kind: provider_kind]() -> String:
    """The stable text label of a provider kind
    (`class`/`value`/`factory`/`alias`/`assisted`)."""
    comptime if kind._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
        return String("value")
    comptime if kind._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant():
        return String("factory")
    comptime if kind._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant():
        return String("alias")
    comptime if kind._get_enum_discriminant() == provider_kind.assisted_provider._get_enum_discriminant():
        return String("assisted")
    return String("class")


@inline(.always)
def is_override_origin[origin: provider_origin]() -> Bool:
    """True when the origin is one of the `override` family."""
    comptime d = origin._get_enum_discriminant()
    comptime oc = provider_origin.override_class._get_enum_discriminant()
    comptime ov = provider_origin.override_value._get_enum_discriminant()
    comptime of = provider_origin.override_factory._get_enum_discriminant()
    return comptime (d == oc or d == ov or d == of)


@inline(.always)
def provider_origin_label[origin: provider_origin]() -> String:
    """The stable text label of a registration source (graph metadata).

    P2 additions: the keyed family, provider decoration, and assisted
    registration sources.
    """
    comptime d = origin._get_enum_discriminant()
    comptime if d == provider_origin.register_value._get_enum_discriminant():
        return String("register_value[T]")
    comptime if d == provider_origin.use_value._get_enum_discriminant():
        return String("use_value[T]")
    comptime if d == provider_origin.register_factory._get_enum_discriminant():
        return String("register_factory[T, factory]")
    comptime if d == provider_origin.use_provider._get_enum_discriminant():
        return String("use_provider[T, factory]")
    comptime if d == provider_origin.register_alias._get_enum_discriminant():
        return String("register_alias[From, To]")
    comptime if d == provider_origin.register_linear._get_enum_discriminant():
        return String("register[T] (linear overload)")
    comptime if d == provider_origin.override_class._get_enum_discriminant():
        return String("override[T]")
    comptime if d == provider_origin.override_value._get_enum_discriminant():
        return String("override_value[T]")
    comptime if d == provider_origin.override_factory._get_enum_discriminant():
        return String("override_factory[T, factory]")
    comptime if d == provider_origin.register_keyed_class._get_enum_discriminant():
        return String("register_keyed[T, K]")
    comptime if d == provider_origin.register_keyed_value._get_enum_discriminant():
        return String("register_keyed_value[T, K]")
    comptime if d == provider_origin.register_keyed_factory._get_enum_discriminant():
        return String("register_keyed_factory[T, K, factory]")
    comptime if d == provider_origin.decorate._get_enum_discriminant():
        return String("decorate_with[T, D]")
    comptime if d == provider_origin.register_assisted._get_enum_discriminant():
        return String("register_assisted[T, P, factory]")
    return String("register[T]")


@inline(.always)
def graph_bool[b: Bool]() -> String:
    """Renders a comptime Bool as the JSON literals `true`/`false`."""
    comptime if b:
        return String("true")
    return String("false")


@inline(.always)
def graph_separator[fmt: graph_render]() -> String:
    """The fragment separator for a render format.

    JSON fragments join with a comma; DOT statements and explanation
    blocks join with a newline.
    """
    comptime if fmt._get_enum_discriminant() == graph_render.dot._get_enum_discriminant():
        return String("\n")
    comptime if fmt._get_enum_discriminant() == graph_render.explain._get_enum_discriminant():
        return String("\n")
    return String(",")


# ===----------------------------------------------------------------------=== #
# Type-level chain (seen-sets and alias paths)
# ===----------------------------------------------------------------------=== #


trait ChainLike:
    """A compile-time chain of types with containment and rendering."""

    @staticmethod
    def contains[T: AnyType]() -> Bool:
        """True when `T` appears anywhere in the chain."""
        return False

    @staticmethod
    def render() -> String:
        """Renders the chain as `A -> B -> C`."""
        return String("")


struct TypeChain[H: AnyType, Rest: AnyType](ChainLike):
    """A compile-time cons list of types. `EmptyChain` terminates it."""
    @staticmethod
    def contains[T: AnyType]() -> Bool:
        comptime if Self.H == T:
            return True
        comptime if conforms_to(Self.Rest, ChainLike):
            return chain_contains[Self.Rest, T]()
        return False

    @staticmethod
    def render() -> String:
        comptime head = type_name[Self.H]()
        comptime if conforms_to(Self.Rest, ChainLike):
            comptime tail = chain_render[Self.Rest]()
            comptime if tail.byte_length() == 0:
                return String(comptime (head))
            else:
                return String(comptime (head + " -> " + tail))
        return String(comptime (head))


struct EmptyChain(ChainLike):
    """The empty `TypeChain`."""
    pass


@inline(.always)
def chain_contains[chain: AnyType, T: AnyType]() -> Bool:
    """Dispatches `contains[T]` over a chain type value."""
    comptime if conforms_to(chain, ChainLike):
        return chain.contains[T]()
    return False


@inline(.always)
def chain_render[chain: AnyType]() -> String:
    """Renders a chain type value for diagnostics."""
    comptime if conforms_to(chain, ChainLike):
        return chain.render()
    return ""


# ===----------------------------------------------------------------------=== #
# Registry query contract (implemented by the compile-time registry chain)
# ===----------------------------------------------------------------------=== #


trait ProviderQueryable:
    """Compile-time queries the registry chain answers about providers.

    Both the empty registry and every provider-chain node conform, so
    generic code (dependency graph walks, alias resolution) can query
    provider existence and lifetimes without knowing the chain shape.
    """

    @staticmethod
    def provides[service: Movable & Deinitable]() -> Bool:
        """True when some provider in the chain provides `service`."""
        return False

    @staticmethod
    def provides_any[service: AnyType]() -> Bool:
        """True when some provider in the chain provides `service`.

        Relaxed-bound companion of `provides`: usable for linear services,
        which do not conform to `Movable & Deinitable` and therefore cannot
        be passed to the regular query.
        """
        return False

    @staticmethod
    def scope_of[service: Movable & Deinitable]() -> provider_scope:
        """The lifetime of the provider registered for `service`."""
        return materialize[provider_scope.transient]()

    @staticmethod
    def kind_of[service: Movable & Deinitable]() -> provider_kind:
        """The kind of the provider registered for `service`.

        Only meaningful when `provides[service]` is true.
        """
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def alias_path_from[service: Movable & Deinitable, depth: Int]() -> String:
        """Follows the alias chain for `service`, reporting a cycle path.

        Returns a non-empty `String` when the chain is still following
        aliases after `depth` steps (a cycle, or a pathological chain);
        an empty `String` when it terminates at a non-alias provider.
        """
        return String("")

    @staticmethod
    def keyed_names_for[service: AnyType]() -> String:
        """Lists the keyed registrations of `service` in registration
        order (P2-01 diagnostics): `'T' (key: 'K')`, comma-separated.

        Unkeyed chains answer with an empty `String`.
        """
        return String("")


@inline(.always)
def chain_provides[chain: AnyType, service: Movable & Deinitable]() -> Bool:
    """Dispatches `provides` over a chain type value."""
    comptime if conforms_to(chain, ProviderQueryable):
        return chain.provides[service]()
    return False


@inline(.always)
def chain_provides_any[chain: AnyType, service: AnyType]() -> Bool:
    """Dispatches the relaxed-bound `provides_any` over a chain type value."""
    comptime if conforms_to(chain, ProviderQueryable):
        return chain.provides_any[service]()
    return False


@inline(.always)
def H_provides_any[H: ProviderSpec, service: AnyType]() -> Bool:
    """Dispatches the relaxed-bound `provides_any` over a descriptor."""
    return H.provides_any[service]()


@inline(.always)
def chain_scope_of[chain: AnyType, service: Movable & Deinitable]() -> provider_scope:
    """Dispatches `scope_of` over a chain type value."""
    comptime if conforms_to(chain, ProviderQueryable):
        return chain.scope_of[service]()
    return materialize[provider_scope.transient]()


@inline(.always)
def chain_scope_of_any[chain: AnyType, service: AnyType]() -> provider_scope:
    """Dispatches the relaxed-bound `scope_of` over a chain type value
    (safe default `transient` for unbounded service types)."""
    comptime if conforms_to(chain, ProviderQueryable):
        comptime if conforms_to(service, Movable & Deinitable):
            return chain.scope_of[service]()
    return materialize[provider_scope.transient]()


@inline(.always)
def chain_alias_path[chain: AnyType, service: Movable & Deinitable, depth: Int]() -> String:
    """Dispatches `alias_path_from` over a chain type value."""
    comptime if conforms_to(chain, ProviderQueryable):
        return chain.alias_path_from[service, depth]()
    return String("")


# ===----------------------------------------------------------------------=== #
# Resolver contracts
# ===----------------------------------------------------------------------=== #


trait DependencyResolver:
    """The capability to resolve a requested dependency type.

    Implementations are the runtime `Container` and `Scope` values. The
    bound is intentionally loose (`Movable & Deinitable`): the container
    resolves Injectable services as well as value, factory and alias
    provided types, and provider descriptors narrow the bound with
    `comptime if conforms_to` checks that produce precise diagnostics.
    """

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        """Returns an instance of `T` according to its registered provider."""
        ...

    def resolve_optional[T: Movable & Deinitable](mut self) raises -> Optional[T]:
        """Resolves `T` when a provider exists; `None` when it does not.

        P2-04 optional dependencies. The default implementation raises
        (MJDI-R005) so a custom resolver never silently reports absence:
        `Container` and `Scope` answer the question at compile time for
        their own registry — absent providers compile to a `None` return
        with no runtime probing — and construction failures of a present
        provider propagate unchanged.
        """
        raise Error(optional_unsupported_message[T]())

    def resolve_all[T: Movable & Deinitable](mut self) raises -> List[T]:
        """Returns every implementation of `T` the registry declares, in
        registration order (P2-03 multi-bindings).

        The default implementation raises (MJDI-R006): custom resolvers
        must opt in deliberately. `Container` and `Scope` walk their own
        compile-time registry chains.
        """
        raise Error(multi_unsupported_message[T]())

    def resolve_assisted[T: Movable & Deinitable, P: Movable & Deinitable](
        mut self, var param: P
    ) raises -> T:
        """Constructs the assisted service `T` with the runtime parameter
        `param` (P2-07 assisted injection).

        The default implementation raises (MJDI-R008): custom resolvers
        must opt in deliberately, mirroring `resolve_optional` (R005) and
        `resolve_all` (R006). `Container` and `Scope` construct the
        service through their compile-time-validated assisted path.
        """
        raise Error(assisted_context_unsupported_message[T]())




trait ProviderContext(DependencyResolver):
    """Runtime capabilities provider descriptors use during resolution.

    The container (and scope) implement this contract so descriptors can
    construct services and reach their runtime slots without knowing
    container internals.
    """

    def accepts_scoped(self) -> Bool:
        """True when scoped providers may be resolved in this context.

        Runtime dispatch: comptime-if conditions referencing later generic
        parameters of multi-parameter functions are unreliable on the
        current compiler, so this context query is answered at runtime.
        """
        return False

    def has_singleton_slot[T: Movable & Deinitable](self) -> Bool:
        """True when the singleton slot for `T` already holds an instance."""
        ...

    def singleton_copy[T: Movable & Deinitable](mut self) raises -> T:
        """Returns a copy of the cached canonical instance for `T`."""
        ...

    def cache_singleton[T: Movable & Deinitable](mut self, var instance: T) raises:
        """Stores `instance` as the canonical singleton instance for `T`."""
        ...

    def has_value_slot[T: Movable & Deinitable](self) -> Bool:
        """True when the value slot for `T` holds a value."""
        ...

    def value_copy[T: Movable & Deinitable](self) raises -> T:
        """Returns a copy of the value stored for `T`."""
        ...

    def set_value_slot[T: Movable & Deinitable](mut self, var value: T) raises:
        """Stores `value` in the value slot for `T`."""
        ...

    def construct_service[T: Movable & Deinitable](mut self) raises -> T:
        """Constructs `T` through its Injectable construction contract."""
        ...

    def note_factory_run[T: Movable & Deinitable](mut self) -> None:
        """Observability hook: a factory provider is about to run.

        The default is a no-op; the container and scope record a lifecycle
        trace event and a cache-statistics counter when the corresponding
        specialization is enabled (`traced=True` / `collect_stats=True`).
        """
        return

trait ProviderValidator:
    """Compile-time validation callbacks the registry chain invokes.

    The concrete validator lives in `dependency_graph.mojo`; declaring the
    contract here lets descriptors participate in validation without an
    import cycle.
    """

    @staticmethod
    def validate_class[service: AnyType, scope: provider_scope, chain: ProviderQueryable]() -> None:
        """Validates a class provider for `service` with lifetime `scope`.

        The service bound is `AnyType` so linear providers (whose service
        types opt out of `Movable`/`Deinitable`) run the same graph
        validation as regular class providers.
        """
        ...

    @staticmethod
    def validate_factory_dep[
        service: AnyType,
        dep: AnyType,
        scope: provider_scope,
        chain: ProviderQueryable,
    ]() -> None:
        """Validates ONE declared factory dependency (P2-12).

        `dep` is guaranteed DECLARED — the calling descriptor checks the
        `NoDep` sentinel on its own concrete parameters before
        dispatching, because trait-forwarded type comparisons are not
        reliable on the target compiler (the descriptor-side `comptime`
        conditions on `Self` parameters are). The default is a no-op so
        the contract stays backward compatible.
        """
        return

    # Alias validation is performed directly by AliasProvider.validate_with,
    # which references its own concrete From/To parameters.


# ===----------------------------------------------------------------------=== #
# Graph rendering contract (implemented by the introspection layer)
# ===----------------------------------------------------------------------=== #


trait GraphRenderer:
    """Compile-time graph rendering callbacks descriptors invoke.

    The concrete renderer lives in `graph.mojo`; declaring the contract
    here lets descriptors render nodes, dependency edges, and validation
    problems without importing the reflection machinery that walks
    `Inject` fields (which would create an import cycle with `inject`).
    All parameters are concrete per descriptor, so the renderer can
    reflect over the service type.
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
        """Renders one provider node (JSON object, DOT statement, or
        explanation block) for the described descriptor.

        `alias_target` carries the alias target type for alias providers;
        every other kind passes the `EmptyChain` placeholder (the renderer
        consults it only for aliases).
        """
        return String("")

    @staticmethod
    def render_dependencies[
        service: AnyType,
        kind: provider_kind,
        alias_target: Movable & Deinitable,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        """Renders the dependency edges of the described descriptor.

        JSON renders edge objects, DOT renders edge statements, and the
        explain format renders `  <dependency> — <kind>, <lifetime>` lines.
        Only class and alias (source) providers have Inject dependencies.
        `alias_target` is the alias target type for aliases; other kinds
        pass the `EmptyChain` placeholder.
        """
        return String("")

    @staticmethod
    def render_factory_dependencies[
        service: AnyType,
        d1: AnyType,
        d2: AnyType,
        d3: AnyType,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        """Renders the declared dependency edges of a factory provider
        (P2-12): one `service -> declared-dep` edge per non-`NoDep` slot.

        JSON renders edge objects flagged with `"declared": true`; DOT
        renders dashed edge statements; the explain format renders
        `  <dependency> — declared factory dependency` lines. Empty output
        means the factory declared no dependencies.
        """
        return String("")

    @staticmethod
    def render_problems[
        service: AnyType,
        kind: provider_kind,
        scope: provider_scope,
        alias_target: Movable & Deinitable,
        chain: ProviderQueryable,
        fmt: graph_render,
    ]() -> String:
        """Renders the validation problems of the described descriptor.

        JSON renders a quoted, comma-separated fragment list; DOT renders
        invalid-node styling; the explain format renders problem lines.
        Empty output means the node is valid.
        """
        return String("")


# ===----------------------------------------------------------------------=== #
# Provider descriptor trait
# ===----------------------------------------------------------------------=== #


trait ProviderSpec(Defaultable, Movable, Deinitable):
    """A compile-time provider description.

    Conforming descriptors state which service type they provide, how they
    supply it, and which runtime slot operations they support. The registry
    chain dispatches on these members; the container never matches on
    descriptor types directly.
    """

    @staticmethod
    def provides[service: Movable & Deinitable]() -> Bool:
        """True when this descriptor provides the service type."""
        return False

    @staticmethod
    def provides_any[service: AnyType]() -> Bool:
        """Relaxed-bound companion of `provides`; linear descriptors answer
        here for their (non-movable) service types."""
        return False

    @staticmethod
    def provides_base[service: AnyType]() -> Bool:
        """True when this descriptor serves the unkeyed abstraction
        `service` in a multi-binding collection (P2-03).

        Unkeyed descriptors answer for their own service type; keyed
        descriptors answer for the wrapped base type. Linear services
        never answer (they are not movable, so they cannot join a
        collection).
        """
        return False

    @staticmethod
    def keyed_registration_for[service: AnyType]() -> String:
        """The qualified name of this keyed registration when it provides
        `service` under a key; empty for unkeyed descriptors (P2-01
        diagnostics: the unkeyed missing-provider message lists the keyed
        registrations that exist for the same abstraction)."""
        return String("")

    @staticmethod
    def supply_base_as[service: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> service:
        """Resolves one multi-binding element for the base abstraction
        `service` (P2-03).

        Unkeyed descriptors delegate to their ordinary `supply_as`; keyed
        descriptors resolve their `Keyed[service, K]` registration and
        unwrap the instance, so an element of a collection reads exactly
        like a direct dependency of the same abstraction.
        """
        comptime assert False, "mjdi internal: provider descriptor did not implement supply_base_as"

    @staticmethod
    def supply_assisted[
        service: Movable & Deinitable, P: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext
    ](mut c: C, var param: P) raises -> service:
        """Constructs the assisted service with a runtime parameter
        (P2-07). Only the AssistedProvider implements it; every other
        descriptor rejects the assisted path (the chain walk only
        dispatches here for descriptors that provide the requested
        service).
        """
        comptime assert False, "mjdi internal: this provider kind is not assisted"

    @staticmethod
    def kind() -> provider_kind:
        """The category of this provider."""
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        """The lifetime of instances this provider hands out."""
        return materialize[provider_scope.transient]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        """The effective lifetime when resolved through `chain`.

        Defaults to this descriptor's own scope; alias descriptors override
        to follow their target's scope recursively.
        """
        return materialize[provider_scope.transient]()

    @staticmethod
    def alias_cycle_path[chain: ProviderQueryable, depth: Int]() -> String:
        """Follows an alias chain from this descriptor, reporting cycles.

        Non-alias descriptors terminate the chain (empty `String`).
        """
        return String("")

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        """Lets a validator inspect this descriptor's configuration.

        `chain` is the registry chain containing this descriptor; `rest` is
        the chain of providers registered *before* it (the tail). Override
        descriptors use `rest` to assert that the service they replace was
        actually registered.
        """
        return

    @staticmethod
    def supply_as[service: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> service:
        """Produces the service instance using context `c` and chain `chain`.

        The chain is passed so descriptors (aliases in particular) can
        query the effective scope of their target provider.
        """
        comptime assert False, "mjdi internal: provider descriptor did not implement supply_as"

    # Runtime slot operations (unsupported by default).

    def slot_has_value(self) -> Bool:
        """True when this descriptor's runtime slot holds a value."""
        return False

    def slot_fill[service: Movable & Deinitable](mut self, var instance: service) raises:
        """Stores `instance` in this descriptor's runtime slot."""
        comptime assert False, "mjdi internal: this provider kind has no runtime slot"

    def slot_copy[service: Movable & Deinitable](self) raises -> service:
        """Returns a copy of the value in this descriptor's runtime slot."""
        comptime assert False, "mjdi internal: this provider kind has no runtime slot"

    def slot_clear(mut self) -> None:
        """Releases the value in this descriptor's runtime slot, if any."""
        return

    def mirror_slot_into(self, mut dst: Self) raises:
        """Copies this descriptor's value slot into `dst`'s slot.

        Used when a scope is created so value providers configured on the
        container are visible inside the scope. Only value-provider
        descriptors carry a mirrored slot.
        """
        return

    def mirror_cache_into(self, mut dst: Self) raises:
        """Copies this descriptor's cached canonical instance into
        `dst`'s slot (P2-10 child scopes: copy-inheritance).

        Only cacheable descriptors implement it (class/factory/alias and
        their decorated forms); the copy requires the service to be
        Copyable, which cached registrations already enforce. The child
        owns its copy: the parent's release never touches it, and no
        lifetime relationship exists between the two.
        """
        return

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        """Fails compilation when this descriptor duplicates a provider in
        `chain` (the providers registered BEFORE it).

        Aliases skip this check by default because aliasing an
        already-registered type is the documented override mechanism.
        Override registrations (`override*`) skip it too — replacing an
        existing provider is their purpose; they instead validate in
        `validate_with` that the service they replace was registered.
        """
        return

    # --- graph-introspection surface (P1-01 / P1-04) ---

    @staticmethod
    def service_name() -> String:
        """The readable name of the service this descriptor provides."""
        return String("")

    @staticmethod
    def registration() -> provider_origin:
        """Which registration method produced this descriptor."""
        return materialize[provider_origin.register]()

    @staticmethod
    def service_is_copyable() -> Bool:
        """True when the provided service type conforms to `Copyable`."""
        return False

    @staticmethod
    def service_is_linear() -> Bool:
        """True when the provided service type is a linear service."""
        return False

    @staticmethod
    def alias_target_name() -> String:
        """The alias target's name (empty for non-alias descriptors)."""
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        """Renders this node through renderer `G` in format `fmt`."""
        return String("")

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        """Renders this node's dependency edges through renderer `G`."""
        return String("")

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        """Renders this node's validation problems through renderer `G`."""
        return String("")


# ===----------------------------------------------------------------------=== #
# Descriptors
# ===----------------------------------------------------------------------=== #


struct ClassProvider[
    T: Movable & Deinitable,
    scope: provider_scope,
    origin: provider_origin = provider_origin.register,
](ProviderSpec):
    """Provides `T` by invoking its Injectable construction contract.

    Runtime state: a singleton cache slot, used only when `scope` is
    `singleton`.
    """

    var _cached: Optional[Self.T]

    def __init__(out self):
        self._cached = Optional[Self.T](None)

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        """A class provider uses its own registered lifetime."""
        return materialize[Self.scope]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        return Self.supply_as[U, chain, C](c)

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime if is_singleton_scope[Self.scope]():
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_message[Self.T, "singleton class"]()
            if c.has_singleton_slot[Self.T]():
                return rebind_var[U](c.singleton_copy[Self.T]())
            else:
                var instance = c.construct_service[Self.T]()
                c.cache_singleton[Self.T](instance^)
                return rebind_var[U](c.singleton_copy[Self.T]())
        elif is_scoped_scope[Self.scope]():
            if not c.accepts_scoped():
                raise Error(scoped_from_container_message[Self.T]())
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_message[Self.T, "scoped class"]()
            if c.has_singleton_slot[Self.T]():
                return rebind_var[U](c.singleton_copy[Self.T]())
            else:
                var instance = c.construct_service[Self.T]()
                c.cache_singleton[Self.T](instance^)
                return rebind_var[U](c.singleton_copy[Self.T]())
        else:
            return rebind_var[U](c.construct_service[Self.T]())

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        _assert_override_target[Self.T, materialize[Self.origin](), rest]()
        return V.validate_class[Self.T, materialize[Self.scope](), chain]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime if not is_override_origin[Self.origin]():
            comptime assert not chain_provides[chain, Self.T](), duplicate_provider_message[Self.T]()

    def slot_has_value(self) -> Bool:
        return self._cached is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Self.T, "mjdi internal: slot_fill type mismatch"
        self._cached = rebind_var[Optional[Self.T]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Self.T, "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._cached.value().copy())
        else:
            comptime assert False, not_copyable_message[Self.T, "singleton class"]()

    def slot_clear(mut self) -> None:
        # Lifecycle notification before the canonical instance is dropped:
        # a cached class-provider instance whose type declares the hook
        # receives pre_destruct while it is still fully usable.
        comptime if conforms_to(Self.T, InjectableLifecycle):
            if self._cached is not None:
                self._cached.value().pre_destruct()
        self._cached = Optional[Self.T](None)

    def mirror_cache_into(self, mut dst: Self) raises:
        # P2-10 copy-inheritance: the child scope receives its OWN copy
        # of a canonical instance the parent already resolved. The copy
        # is an ordinary consumer copy — no post_construct ran for it
        # and no pre_destruct will run for it (the parent's canonical
        # keeps its own lifecycle).
        comptime if conforms_to(Self.T, Copyable):
            if self._cached is not None:
                dst._cached = Optional[Self.T](self._cached.value().copy())

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Self.T]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[Self.origin]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return conforms_to(Self.T, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        return is_linear[Self.T]()

    @staticmethod
    def alias_target_name() -> String:
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.T,
            materialize[provider_kind.class_provider](),
            materialize[Self.scope](),
            materialize[Self.origin](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_dependencies[
            Self.T,
            materialize[provider_kind.class_provider](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_problems[
            Self.T,
            materialize[provider_kind.class_provider](),
            materialize[Self.scope](),
            EmptyChain,
            chain,
            fmt,
        ]()


struct ValueProvider[
    T: Movable & Deinitable,
    origin: provider_origin = provider_origin.register_value,
](ProviderSpec):
    """Provides `T` from a runtime value the application supplies.

    The type-level registry only records that `T` is value-provided; the
    actual value is stored in the descriptor's runtime slot once the
    application calls `container.set_value[T](...)`.
    """

    var _value: Optional[Self.T]

    def __init__(out self):
        self._value = Optional[Self.T](None)

    def mirror_slot_into(self, mut dst: Self) raises:
        comptime if conforms_to(Self.T, Copyable):
            if self._value is not None:
                dst._value = Optional[Self.T](self._value.value().copy())

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.value_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[provider_scope.transient]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        return Self.supply_as[U, chain, C](c)

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        if not c.has_value_slot[Self.T]():
            raise Error(value_not_provided_message[Self.T]())
        return rebind_var[U](c.value_copy[Self.T]())

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        _assert_override_target[Self.T, materialize[Self.origin](), rest]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime if not is_override_origin[Self.origin]():
            comptime assert not chain_provides[chain, Self.T](), duplicate_provider_message[Self.T]()
        comptime assert conforms_to(Self.T, Copyable), not_copyable_message[Self.T, "value"]()

    def slot_has_value(self) -> Bool:
        return self._value is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Self.T, "mjdi internal: slot_fill type mismatch"
        self._value = rebind_var[Optional[Self.T]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Self.T, "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._value.value().copy())
        else:
            comptime assert False, not_copyable_message[Self.T, "value"]()

    def slot_clear(mut self) -> None:
        # Value slots hold configuration, not lifecycle state; they survive
        # close_scope and are replaced only by set_value. No lifecycle
        # notification: mjdi never constructs value-provider values.
        return

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Self.T]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[Self.origin]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return conforms_to(Self.T, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        return is_linear[Self.T]()

    @staticmethod
    def alias_target_name() -> String:
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.T,
            materialize[provider_kind.value_provider](),
            materialize[provider_scope.transient](),
            materialize[Self.origin](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return String("")

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_problems[
            Self.T,
            materialize[provider_kind.value_provider](),
            materialize[provider_scope.transient](),
            EmptyChain,
            chain,
            fmt,
        ]()


struct FactoryProvider[
    T: Movable & Deinitable,
    factory: def() raises thin -> T,
    scope: provider_scope,
    origin: provider_origin = provider_origin.register_factory,
    D1: AnyType = NoDep,
    D2: AnyType = NoDep,
    D3: AnyType = NoDep,
](ProviderSpec):
    """Provides `T` by invoking a compile-time registered factory function.

    The factory is invoked at runtime, never during registration. With the
    `transient` scope (the default for `register_factory` and
    `use_provider`) the factory runs once per resolution. With `singleton`
    or `scoped`, the factory runs once per owning context (container or
    scope) and consumers receive copies of the canonical product, which
    requires `T` to be `Copyable` — the same rule as cached class
    providers. Factories must not capture mutable state.

    P2-12 — declared dependency metadata: `D1`/`D2`/`D3` optionally name
    the dependency types the factory resolves at runtime (registered
    through `register_factory_with_deps` / `use_provider_with_deps` or the
    `deps` arguments of the plain spellings). Declared deps join graph
    validation (registration, cycles, lifetime rules) and render as
    dependency edges in the graph export; an undeclared dependency inside
    the factory body remains opaque runtime behavior — mjdi never claims
    to see it.
    """

    var _cached: Optional[Self.T]

    def __init__(out self):
        self._cached = Optional[Self.T](None)

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.factory_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        """A factory provider uses its own registered lifetime."""
        return materialize[Self.scope]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime if not is_override_origin[Self.origin]():
            comptime assert not chain_provides[chain, Self.T](), duplicate_provider_message[Self.T]()

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        _assert_override_target[Self.T, materialize[Self.origin](), rest]()
        comptime if is_declared_dep[Self.D1]():
            V.validate_factory_dep[Self.T, Self.D1, materialize[Self.scope](), chain]()
        comptime if is_declared_dep[Self.D2]():
            V.validate_factory_dep[Self.T, Self.D2, materialize[Self.scope](), chain]()
        comptime if is_declared_dep[Self.D3]():
            V.validate_factory_dep[Self.T, Self.D3, materialize[Self.scope](), chain]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        return Self.supply_as[U, chain, C](c)

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime if is_singleton_scope[Self.scope]():
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_message[Self.T, "singleton factory"]()
            if c.has_singleton_slot[Self.T]():
                return rebind_var[U](c.singleton_copy[Self.T]())
            else:
                c.note_factory_run[Self.T]()
                var instance = _run_factory[Self.T, Self.factory]("constructing the singleton canonical instance")
                c.cache_singleton[Self.T](instance^)
                return rebind_var[U](c.singleton_copy[Self.T]())
        elif is_scoped_scope[Self.scope]():
            if not c.accepts_scoped():
                raise Error(scoped_from_container_message[Self.T]())
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_message[Self.T, "scoped factory"]()
            if c.has_singleton_slot[Self.T]():
                return rebind_var[U](c.singleton_copy[Self.T]())
            else:
                c.note_factory_run[Self.T]()
                var instance = _run_factory[Self.T, Self.factory]("constructing the scoped canonical instance")
                c.cache_singleton[Self.T](instance^)
                return rebind_var[U](c.singleton_copy[Self.T]())
        else:
            c.note_factory_run[Self.T]()
            return rebind_var[U](_run_factory[Self.T, Self.factory]("resolving the transient instance"))

    def slot_has_value(self) -> Bool:
        return self._cached is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Self.T, "mjdi internal: slot_fill type mismatch"
        self._cached = rebind_var[Optional[Self.T]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Self.T, "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._cached.value().copy())
        else:
            comptime assert False, not_copyable_message[Self.T, "singleton factory"]()

    def slot_clear(mut self) -> None:
        # Lifecycle notification before the cached factory product is
        # dropped: mjdi owns and releases the canonical product, so a type
        # that declares the hook receives pre_destruct here (the factory,
        # not mjdi, performed the construction — no post_construct).
        comptime if conforms_to(Self.T, InjectableLifecycle):
            if self._cached is not None:
                self._cached.value().pre_destruct()
        self._cached = Optional[Self.T](None)

    def mirror_cache_into(self, mut dst: Self) raises:
        # P2-10 copy-inheritance (see ClassProvider's for the semantics).
        comptime if conforms_to(Self.T, Copyable):
            if self._cached is not None:
                dst._cached = Optional[Self.T](self._cached.value().copy())

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Self.T]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[Self.origin]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return conforms_to(Self.T, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        return is_linear[Self.T]()

    @staticmethod
    def alias_target_name() -> String:
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.T,
            materialize[provider_kind.factory_provider](),
            materialize[Self.scope](),
            materialize[Self.origin](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        # P2-12: the only dependencies a factory can declare statically.
        return G.render_factory_dependencies[
            Self.T,
            Self.D1,
            Self.D2,
            Self.D3,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_problems[
            Self.T,
            materialize[provider_kind.factory_provider](),
            materialize[Self.scope](),
            EmptyChain,
            chain,
            fmt,
        ]()


struct AliasProvider[From: Movable & Deinitable, To: Movable & Deinitable](
    ProviderSpec
):
    """Binds requests for `From` to the provider registered for `To`.

    Mojo's value type system has no subtyping, so an alias cannot hand out
    an instance of a different type; instead the alias binds `From` to the
    *lifetime configuration* of `To`'s provider: resolving `From`
    constructs `From` through its own Injectable contract and caches it
    with the effective scope (singleton/scoped/transient) that `To`'s
    provider resolves to. To share an implementation, prefer composition:

        struct UserRepository(Injectable):
            var impl: Inject[SqlUserRepository]

    The registry validates that `To` is registered as a class provider,
    that `From` is Injectable, and that alias chains terminate.
    """

    var _cached: Optional[Self.From]

    def __init__(out self):
        self._cached = Optional[Self.From](None)

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Self.From

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Self.From

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.From

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.alias_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[provider_scope.transient]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        return Self.supply_as[U, chain, C](c)

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime effective = chain_scope_of[chain, Self.To]()
        comptime if is_scoped_scope[effective]():
            if not c.accepts_scoped():
                raise Error(scoped_from_container_message[Self.From]())
            if c.has_singleton_slot[Self.From]():
                return rebind_var[U](c.singleton_copy[Self.From]())
            else:
                var instance = c.construct_service[Self.From]()
                c.cache_singleton[Self.From](instance^)
                return rebind_var[U](c.singleton_copy[Self.From]())
        elif is_singleton_scope[effective]():
            comptime if not conforms_to(Self.From, Copyable):
                comptime assert False, not_copyable_message[Self.From, "singleton class"]()
            if c.has_singleton_slot[Self.From]():
                return rebind_var[U](c.singleton_copy[Self.From]())
            else:
                var instance = c.construct_service[Self.From]()
                c.cache_singleton[Self.From](instance^)
                return rebind_var[U](c.singleton_copy[Self.From]())
        else:
            return rebind_var[U](c.construct_service[Self.From]())

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        """An alias inherits the effective scope of its target."""
        return chain_scope_of[chain, Self.To]()

    @staticmethod
    def alias_cycle_path[chain: ProviderQueryable, depth: Int]() -> String:
        """Follows the alias chain with a comptime depth budget."""
        comptime if depth == 0:
            return String(type_name[Self.From]()) + String(" -> ...")
        comptime sub = chain_alias_path[chain, Self.To, depth - 1]()
        comptime if sub.byte_length() > 0:
            return String(comptime (type_name[Self.From]() + " -> " + sub))
        return String("")

    def slot_has_value(self) -> Bool:
        return self._cached is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Self.From, "mjdi internal: slot_fill type mismatch"
        self._cached = rebind_var[Optional[Self.From]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Self.From, "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.From, Copyable):
            return rebind_var[U](self._cached.value().copy())
        else:
            comptime assert False, not_copyable_message[Self.From, "singleton class"]()

    def slot_clear(mut self) -> None:
        # Lifecycle notification before the cached alias instance is
        # dropped: alias canonical instances are constructed through the
        # Injectable contract, so both hooks apply to them.
        comptime if conforms_to(Self.From, InjectableLifecycle):
            if self._cached is not None:
                self._cached.value().pre_destruct()
        self._cached = Optional[Self.From](None)

    def mirror_cache_into(self, mut dst: Self) raises:
        # P2-10 copy-inheritance (see ClassProvider's for the semantics).
        comptime if conforms_to(Self.From, Copyable):
            if self._cached is not None:
                dst._cached = Optional[Self.From](self._cached.value().copy())

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        """Validates the alias configuration against the full chain."""
        comptime assert chain.provides[Self.To](), _alias_missing_target_message[Self.From, Self.To]()
        comptime assert chain.kind_of[Self.To]()._get_enum_discriminant() == provider_kind.class_provider._get_enum_discriminant(), _alias_target_kind_message[Self.From, Self.To]()
        comptime assert conforms_to(Self.From, Injectable), _alias_source_not_injectable_message[Self.From]()
        comptime assert chain_alias_path[chain, Self.To, 32]().byte_length() == 0, _alias_cycle_message[Self.From, Self.To, chain]()

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Self.From]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[provider_origin.register_alias]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return conforms_to(Self.From, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        return is_linear[Self.From]()

    @staticmethod
    def alias_target_name() -> String:
        return type_name[Self.To]()

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.From,
            materialize[provider_kind.alias_provider](),
            materialize[provider_scope.transient](),
            materialize[provider_origin.register_alias](),
            Self.To,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_dependencies[
            Self.From,
            materialize[provider_kind.alias_provider](),
            Self.To,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_problems[
            Self.From,
            materialize[provider_kind.alias_provider](),
            materialize[provider_scope.transient](),
            Self.To,
            chain,
            fmt,
        ]()


@inline(.always)
def _run_factory[T: Movable & Deinitable, factory: def() raises thin -> T](
    operation: StaticString,
) raises -> T:
    """Runs a registered factory and wraps failures in the P0-08 runtime
    error contract (MJDI-R004).

    The factory's own error text is preserved verbatim as the underlying
    cause; the wrapper adds the service type, the operation being
    attempted, and the remediation. Failures stay raisable `Error` values
    (the failure mode is unchanged — only the message gains context).
    """
    try:
        return factory()
    except e:
        raise Error(factory_failure_message[T](String(e), operation))


# ===----------------------------------------------------------------------=== #
# Alias diagnostics (built from the descriptor's own concrete parameters)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _alias_missing_target_message[alias: AnyType, target: AnyType]() -> String:
    """Validation-time variant of the unregistered-alias-target diagnostic.

    Same condition and stable ID as errors.mojo's
    `alias_target_missing_message` (MJDI-E001).
    """
    comptime head = "mjdi: alias for '"
    comptime mid = "' targets '"
    comptime tail = "', which is not registered in this registry."
    return String(comptime (head + type_name[alias]() + mid + type_name[target]() + tail + " [diagnostic MJDI-E001]"))


@inline(.always)
def _alias_target_kind_message[alias: AnyType, target: AnyType]() -> String:
    """The alias-target-kind diagnostic (validation-time variant).

    Same condition and stable ID as registry.mojo's one-parameter
    `_alias_target_kind_message` (MJDI-E017).
    """
    comptime head = "mjdi: alias '"
    comptime mid = "' cannot bind to '"
    comptime tail = (
        "' because the target is not a class provider. Aliases bind to "
        "class providers only, which makes alias cycles impossible by "
        "construction. [diagnostic MJDI-E017]"
    )
    return String(comptime (head + type_name[alias]() + mid + type_name[target]() + tail))


@inline(.always)
def _alias_source_not_injectable_message[alias: AnyType]() -> String:
    """The alias-source-not-Injectable diagnostic.

    Stable diagnostic ID: MJDI-E018 (see diagnostics/catalog.json).
    """
    comptime head = "mjdi: alias source '"
    comptime tail = "' does not conform to the Injectable trait."
    return String(comptime (head + type_name[alias]() + tail + " [diagnostic MJDI-E018]"))


@inline(.always)
def _alias_cycle_message[alias: Movable & Deinitable, target: Movable & Deinitable, chain: ProviderQueryable]() -> String:
    """The circular-alias diagnostic (validation-time variant).

    Same condition and stable ID as registry.mojo's
    `_alias_cycle_path_diagnostic` (MJDI-E019).
    """
    comptime head = "mjdi: circular alias detected involving '"
    comptime mid = "'. Alias path: "
    comptime tail = (
        ". An alias must eventually resolve through a non-alias provider."
        " [diagnostic MJDI-E019]"
    )
    return String(comptime (head + type_name[alias]() + mid + chain.alias_path_from[target, 32]() + tail))


# ===----------------------------------------------------------------------=== #
# Override-target guard (shared by the descriptor validators)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _assert_override_target[T: AnyType, origin: provider_origin, rest: ProviderQueryable]() -> None:
    """Comptime guard: an override descriptor must replace a provider that
    really was registered in the chain *before* it.

    Registration-time asserts do not fire for `comptime` registry chains
    (method bodies are not executed there), so — exactly like the linear
    annotation guard — the check also runs during graph validation, which
    `Container` construction always monomorphizes.
    """
    comptime if is_override_origin[origin]():
        comptime assert chain_provides_any[rest, T](), override_missing_target_message[T]()




# ===----------------------------------------------------------------------=== #
# Runtime error helpers
# ===----------------------------------------------------------------------=== #

