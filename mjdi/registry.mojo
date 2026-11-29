# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# The compile-time provider registry.
#
# The registry is an immutable, type-level linked list. `Registry()` is the
# empty registry; every `register*` call returns a NEW registry whose type
# encodes the accumulated provider set — no mutable global state, no runtime
# registration:
#
#     comptime app_registry = (
#         Registry()
#         .register[UserRepository]()
#         .register[Logger]()
#         .register[UserService]()
#     )
#
# Because the provider set lives in the registry's type parameters, provider
# lookup, duplicate detection, graph validation, and runtime slot access are
# all specialized per registry at compile time.
#
# Each registry node also carries the runtime state for its provider (value
# slots and singleton caches), so a `Container[registry]` instance owns its
# state by owning a registry-chain instance.
#
# v0.8.0 additions:
# - the `override` family (`override`, `override_value`, `override_factory`)
#   — typed override composition (P1-09): replaces the active provider for
#   an already-registered service; the replaced node stays in the chain (its
#   graph validation still holds) but every lookup and resolution dispatch
#   head-first, so the override wins.
# - graph-introspection chain methods (P1-01/P1-04): `graph_nodes`,
#   `graph_edges`, `explain_service` — deterministic registration-order
#   renderings through the `GraphRenderer` contract.
# - runtime slot introspection (P1-06/P1-07/P1-16): `describe_value_slots`
#   (value inventory / missing values) and `collect_cached_services`
#   (release accounting), plus `node_count`/`service_index` used by the
#   container's re-entrancy guard (P1-20).
#

from std.builtin.rebind import rebind_var
from std.collections import List
from std.reflection import reflect

from .assisted import (
    AssistedProvider,
    _reject_bad_assisted,
)
from .decorator import DecoratedProvider, ProviderDecorator
from .errors import (
    alias_target_missing_message,
    duplicate_provider_message,
    not_copyable_message,
    not_injectable_message,
    override_missing_target_message,
    type_name,
)
from .injectable import Injectable
from .keyed import (
    Keyed,
    KeyedClassProvider,
    KeyedFactoryProvider,
    KeyedValueProvider,
    _reject_reserved_key,
)
from .linear import LinearProvider, LinearService, reject_unannotated_linear
from .provider import (
    AliasProvider,
    ClassProvider,
    EmptyChain,
    NoDep,
    FactoryProvider,
    GraphRenderer,
    H_provides_any,
    ProviderContext,
    ProviderQueryable,
    ProviderSpec,
    ProviderValidator,
    TypeChain,
    ValueProvider,
    chain_provides,
    chain_provides_any,
    chain_scope_of,
    graph_render,
    graph_separator,
    is_override_origin,
    is_scoped_scope,
    is_singleton_scope,
    provider_kind,
    provider_origin,
    provider_scope,
)


# ===----------------------------------------------------------------------=== #
# Static chain contracts
# ===----------------------------------------------------------------------=== #


trait ProviderChain(ProviderQueryable):
    """Compile-time provider lookup and resolution dispatch."""

    @staticmethod
    def provide[service: Movable & Deinitable, C: ProviderContext](mut c: C) raises -> service:
        """Produces an instance of `service` from its registered provider."""
        comptime assert False, "mjdi internal: no provider registered (unreachable after validation)"

    @staticmethod
    def validate_with[V: ProviderValidator]() -> None:
        """Runs graph validation over every provider in the chain."""
        return

    @staticmethod
    def node_count() -> Int:
        """The number of provider nodes in this chain (re-entrancy guard)."""
        return 0

    @staticmethod
    def service_index[service: Movable & Deinitable]() -> Int:
        """The position of `service`'s provider, counted from this chain's
        head (0 = the most recently registered provider).

        Returns a unique index per service; used by the runtime re-entrancy
        guard to flag the service type currently being resolved. Only
        meaningful when `provides[service]` is true (resolution asserts
        that first).
        """
        return 0

    @staticmethod
    def graph_nodes[Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        """Renders every node in registration order (oldest first)."""
        return String("")

    @staticmethod
    def graph_edges[Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        """Renders every dependency edge in registration order."""
        return String("")

    @staticmethod
    def explain_service[service: AnyType, Q: ProviderQueryable, G: GraphRenderer]() -> String:
        """Renders the node/dependency/problem fragments for `service`."""
        return String("")

    @staticmethod
    def provide_all_into[service: Movable & Deinitable, C: ProviderContext](
        mut c: C, mut out: List[service]
    ) raises -> None:
        """Resolves every implementation of `service` into `out`, in
        registration order (P2-03 multi-bindings).

        Both unkeyed providers of `service` and keyed registrations whose
        base service is `service` contribute one element each; each
        element's own provider lifetime applies (transient elements are
        constructed fresh; singleton/scoped elements are copies of their
        canonical instances).
        """
        return

    @staticmethod
    def count_base[service: AnyType]() -> Int:
        """The number of providers that serve the base abstraction
        `service` in a multi-binding collection (P2-03 introspection:
        compile-time membership, no resolution)."""
        return 0

    @staticmethod
    def provide_assisted[
        service: Movable & Deinitable, P: Movable & Deinitable, C: ProviderContext
    ](mut c: C, var param: P) raises -> service:
        """Constructs the assisted service `service` with runtime
        parameter `param` (P2-07).

        The walk dispatches head-first exactly like `provide`; the
        matching assisted descriptor runs the user factory with the
        parameter and wires the service's declared dependencies.
        """
        comptime assert False, "mjdi internal: no assisted provider registered (unreachable after validation)"


@inline(.always)
def chain_provide[service: Movable & Deinitable, C: ProviderContext, Q: ProviderChain](
    mut c: C
) raises -> service:
    """Dispatches `provide` over a chain type value."""
    return Q.provide[service, C](c)


@inline(.always)
def chain_provide_all_into[Q: AnyType, service: Movable & Deinitable, C: ProviderContext](
    mut c: C, mut out: List[service]
) raises -> None:
    """Dispatches the multi-binding walk over a chain type value."""
    comptime if conforms_to(Q, ProviderChain):
        Q.provide_all_into[service, C](c, out)
    return


@inline(.always)
def chain_count_base[Q: AnyType, service: AnyType]() -> Int:
    """Dispatches the multi-binding membership count over a chain type
    value."""
    comptime if conforms_to(Q, ProviderChain):
        return Q.count_base[service]()
    return 0


@inline(.always)
def chain_node_count[chain: AnyType]() -> Int:
    """Dispatches `node_count` over a chain type value.

    Routed through a free function (the chain type as an explicit
    parameter) because `comptime` conditions referencing the enclosing
    generic struct's `Self` can mis-evaluate on the target compiler —
    the same discipline every other chain walk in this module uses.
    """
    comptime if conforms_to(chain, ProviderChain):
        return chain.node_count()
    return 0


@inline(.always)
def chain_service_index[chain: AnyType, service: Movable & Deinitable]() -> Int:
    """Dispatches `service_index` over a chain type value."""
    comptime if conforms_to(chain, ProviderChain):
        return chain.service_index[service]()
    return 0


@inline(.always)
def chain_kind_of[Q: ProviderChain, service: Movable & Deinitable]() -> provider_kind:
    """Dispatches `kind_of` over a chain type value."""
    return Q.kind_of[service]()


@inline(.always)
def chain_validate[Q: ProviderChain, V: ProviderValidator]() -> None:
    """Dispatches `validate_with` over a chain type value."""
    return Q.validate_with[V]()


@inline(.always)
def chain_kind_of_disc[Q: ProviderChain, service: Movable & Deinitable]() -> Int:
    """The provider-kind discriminant of `service` within `Q`."""
    return Q.kind_of[service]()._get_enum_discriminant()


@inline(.always)
def _reject_duplicate[T: Movable & Deinitable, Q: ProviderQueryable]() -> None:
    """Comptime guard: `T` must not already be registered in `Q`.

    Uses the relaxed-bound chain query so a linear provider for `T` is
    detected too.
    """
    comptime assert not chain_provides_any[Q, T](), duplicate_provider_message[T]()


@inline(.always)
def _reject_duplicate_any[T: AnyType, Q: ProviderQueryable]() -> None:
    """Comptime guard for unbounded service types (linear registration):
    `T` must not already be registered in `Q`."""
    comptime assert not chain_provides_any[Q, T](), duplicate_provider_message[T]()


@inline(.always)
def _reject_non_copyable_value[T: Movable & Deinitable]() -> None:
    """Comptime guard: value providers hand out copies, so `T` must be Copyable."""
    comptime assert conforms_to(T, Copyable), not_copyable_message[T, "value"]()


@inline(.always)
def _reject_non_copyable_cached_factory[T: Movable & Deinitable, scope: provider_scope]() -> None:
    """Comptime guard: cached factory scopes hand out copies of the product,
    so `T` must be Copyable when the factory registration is not transient."""
    comptime if is_singleton_scope[scope]():
        comptime assert conforms_to(T, Copyable), not_copyable_message[T, "singleton factory"]()
    comptime if is_scoped_scope[scope]():
        comptime assert conforms_to(T, Copyable), not_copyable_message[T, "scoped factory"]()


@inline(.always)
def _reject_bad_alias[From: Movable & Deinitable, To: Movable & Deinitable, Q: ProviderChain]() -> None:
    """Comptime guard: alias target registered, class-provided; From Injectable; acyclic."""
    comptime assert chain_provides[Q, To](), alias_target_missing_message[From, To]()
    comptime assert chain_kind_of_disc[Q, To]() == provider_kind.class_provider._get_enum_discriminant(), _alias_target_kind_message[To]()
    comptime assert conforms_to(From, Injectable), not_injectable_message[From]()
    comptime assert not chain_alias_path[Q, To, 32]().byte_length() > 0, _alias_cycle_path_diagnostic[From, Q, To]()


@inline(.always)
def _reject_override_missing[T: Movable & Deinitable, Q: ProviderQueryable]() -> None:
    """Comptime guard: an override replaces a provider that is already
    registered (the reliable re-check runs at container validation)."""
    comptime assert chain_provides_any[Q, T](), override_missing_target_message[T]()


# ===----------------------------------------------------------------------=== #
# Runtime slot contracts
# ===----------------------------------------------------------------------=== #


trait RuntimeChain:
    """Runtime slot access over a registry-chain instance."""

    def slot_filled[service: Movable & Deinitable](self) -> Bool:
        """True when the slot for `service` holds a value."""
        return False

    def fill_slot[service: Movable & Deinitable](mut self, var instance: service) raises:
        """Stores `instance` in the slot for `service`."""
        comptime assert False, "mjdi internal: no slot for an unregistered service"

    def slot_copy[service: Movable & Deinitable](self) raises -> service:
        """Returns a copy of the value in the slot for `service`."""
        comptime assert False, "mjdi internal: no slot for an unregistered service"

    def clear_slots(mut self) -> None:
        """Releases every cached instance in the chain."""
        return

    def mirror_value_slots(self, mut dst: Self) raises:
        """Copies every filled value slot into the matching slots of `dst`."""
        return

    def mirror_cached_slots(self, mut dst: Self) raises:
        """Copies every filled canonical-instance cache slot into the
        matching slots of `dst` (P2-10 child scopes: the child inherits
        copies of what the parent resolved; see
        docs/named-child-scopes.md for the ownership model)."""
        return

    def describe_value_slots(self, mut report: String) -> Int:
        """Appends one `  <service>: set|MISSING` line per registered value
        provider to `report`, returning the number of missing values.

        This is the value-provider inventory (P1-06): it inspects slots
        only — no service is constructed and no factory runs.
        """
        return 0

    def collect_cached_services(mut self, mut names: List[String]) -> Int:
        """Appends one entry per cached canonical instance to `names`,
        returning the number of cached instances.

        Used by `close()` / `close_scope()` observability (P1-15/P1-16):
        value slots are configuration and are deliberately not reported.
        """
        return 0

    def service_name_at(self, index: Int) -> String:
        """The service name of the provider at `index` counted from this
        chain's head (0 = the most recently registered provider).

        Runtime lookup used by the re-entrancy diagnostic to render the
        resolution path from tracked indices (P1-20); indices match the
        comptime `service_index` numbering.
        """
        return String("")


# ===----------------------------------------------------------------------=== #
# Empty registry
# ===----------------------------------------------------------------------=== #


struct Registry(ProviderChain, RuntimeChain, Defaultable, Movable, Deinitable):
    """The empty provider registry; the starting point for composition.

    Registration methods return a new `ProviderRegistry` node wrapping the
    previous chain, so composing a registry never mutates anything.
    """

    def __init__(out self):
        pass

    def register[T: Movable & Deinitable, scope: provider_scope = provider_scope.transient](
        self,
    ) -> ProviderRegistry[ClassProvider[T, scope], Self] where not conforms_to(T, LinearService):
        """Registers `T` as a class provider with the given lifetime.

        The `where` clause keeps this overload disjoint from the linear
        overload below: a struct conforming to `LinearService` never
        matches here, so it registers through the linear overload instead
        (which enforces the `mjdi_linear` annotation).
        """
        return ProviderRegistry[ClassProvider[T, scope], Self]()

    def register[T: LinearService](
        self,
    ) -> ProviderRegistry[LinearProvider[T], Self]:
        """Registers `T` as a linear service — the linear overload of
        `register`.

        Overload resolution selects it automatically: the regular
        overload's `where not conforms_to(T, LinearService)` clause and
        this overload's `T: LinearService` trait bound partition the
        registration space, so a linear service is recognized by its
        conformance alone — no dedicated method name. `T` must carry the
        `mjdi_linear` annotation. Linear services have exactly one
        lifetime — constructed fresh per use, destroyed explicitly — so
        no scope parameter exists here. Consume them with
        `container.resolve[T](visitor)`.
        """
        reject_unannotated_linear[T]()
        return ProviderRegistry[LinearProvider[T], Self]()

    def register_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T], Self]:
        """Registers `T` as a value provider.

        The application supplies the actual value at runtime through
        `container.set_value[T](...)`; the registry only records the
        provider kind. `T` must be Copyable because consumers receive
        copies of the stored value.
        """
        comptime assert conforms_to(T, Copyable), not_copyable_message[T, "value"]()
        return ProviderRegistry[ValueProvider[T], Self]()

    def register_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope], Self]:
        """Registers `T` as a factory provider.

        `factory` is invoked at runtime. With the default `transient` scope
        the factory runs once per resolution; `singleton` and `scoped`
        cache the product per owning context and hand out copies (which
        requires `T` to be Copyable). Factories must not capture mutable
        state.
        """
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope], Self]()

    def register_alias[From: Movable & Deinitable, To: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[AliasProvider[From, To], Self]:
        """Registers `From` as an alias bound to the provider of `To`.

        The target must already be registered as a class provider, `From`
        must be Injectable, and the alias chain must terminate: a cycle
        (direct or indirect) is rejected at registration time. Aliasing an
        already-registered type overrides it (last registration wins).
        """
        comptime assert Self.provides[To](), alias_target_missing_message[From, To]()
        comptime assert Self.kind_of[To]()._get_enum_discriminant() == provider_kind.class_provider._get_enum_discriminant(), _alias_target_kind_message[To]()
        comptime assert conforms_to(From, Injectable), not_injectable_message[From]()
        comptime assert chain_alias_path[Self, To, 32]().byte_length() == 0, _alias_cycle_path_diagnostic[From, Self, To]()
        return ProviderRegistry[AliasProvider[From, To], Self]()

    # --- decorated registration family (P2-05) ---

    def register_decorated[
        T: Movable & Deinitable,
        D: ProviderDecorator,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[DecoratedProvider[ClassProvider[T, scope], D], Self]:
        """Registers `T` as a decorated class provider; duplicates are
        rejected (see the empty registry's `register_decorated`)."""
        _reject_duplicate[T, type_of(self)]()
        return ProviderRegistry[DecoratedProvider[ClassProvider[T, scope], D], Self]()

    def register_decorated_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D: ProviderDecorator,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        DecoratedProvider[FactoryProvider[T, factory, scope], D], Self
    ]:
        """Registers `T` as a decorated factory provider; duplicates are
        rejected (see the empty registry's spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            DecoratedProvider[FactoryProvider[T, factory, scope], D], Self
        ]()

    # --- assisted registration (P2-07) ---

    def register_assisted[
        T: Movable & Deinitable,
        P: Movable & Deinitable,
        factory: def(P) raises thin -> T,
    ](
        self,
    ) -> ProviderRegistry[AssistedProvider[T, P, factory], Self]:
        """Registers `T` as an assisted service; duplicates are rejected
        (see the empty registry's spelling for the full contract)."""
        _reject_duplicate[T, type_of(self)]()
        return ProviderRegistry[AssistedProvider[T, P, factory], Self]()

    # --- declared-dependency factories (P2-12) ---

    def register_factory_with_deps[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D1: AnyType,
        D2: AnyType = NoDep,
        D3: AnyType = NoDep,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        FactoryProvider[T, factory, scope, provider_origin.register_factory, D1, D2, D3], Self
    ]:
        """Registers `T` as a factory with declared dependencies;
        duplicates are rejected (see the empty registry's spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            FactoryProvider[T, factory, scope, provider_origin.register_factory, D1, D2, D3],
            Self,
        ]()

    def use_provider_with_deps[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D1: AnyType,
        D2: AnyType = NoDep,
        D3: AnyType = NoDep,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        FactoryProvider[T, factory, scope, provider_origin.use_provider, D1, D2, D3], Self
    ]:
        """Registers third-party `T` with a factory that declares its
        dependencies; duplicates are rejected (see the empty registry's
        spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            FactoryProvider[T, factory, scope, provider_origin.use_provider, D1, D2, D3],
            Self,
        ]()

    # --- keyed registration family (P2-01 / P2-02) ---

    def register_keyed[
        T: Movable & Deinitable,
        K: AnyType,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[KeyedClassProvider[T, K, scope], Self]:
        """Registers `T` as a class provider under key `K`; a duplicate of
        the (service, key) pair is rejected (MJDI-E004).

        See the empty registry's `register_keyed` for the full contract.
        """
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        return ProviderRegistry[KeyedClassProvider[T, K, scope], Self]()

    def register_keyed_value[T: Movable & Deinitable, K: AnyType](
        self,
    ) -> ProviderRegistry[KeyedValueProvider[T, K], Self]:
        """Registers `T` as a value provider under key `K`; duplicates are
        rejected and `T` must be Copyable.

        Supply the runtime value with
        `container.set_value[Keyed[T, K]](Keyed[T, K](value))`.
        """
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        _reject_non_copyable_value[T]()
        return ProviderRegistry[KeyedValueProvider[T, K], Self]()

    def register_keyed_factory[
        T: Movable & Deinitable,
        K: AnyType,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[KeyedFactoryProvider[T, K, factory, scope], Self]:
        """Registers `T` as a factory provider under key `K`; duplicates
        are rejected (see the empty registry's spelling for the scope
        rules)."""
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[KeyedFactoryProvider[T, K, factory, scope], Self]()

    # --- typed override family (P1-09) ---

    def override[T: Movable & Deinitable, scope: provider_scope = provider_scope.transient](
        self,
    ) -> ProviderRegistry[ClassProvider[T, scope, provider_origin.override_class], Self] where not conforms_to(T, LinearService):
        """Replaces the active provider for `T` with a class provider.

        `T` must already be registered in this registry (an override
        replaces an existing registration; the check fires reliably at
        container validation). The new provider takes precedence — lookups
        dispatch head-first, so the override wins — while the original node
        remains part of the chain and its graph validation still holds.
        Use this for test composition: register production providers, then
        replace selected ones per test.
        """
        _reject_override_missing[T, type_of(self)]()
        return ProviderRegistry[ClassProvider[T, scope, provider_origin.override_class], Self]()

    def override_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T, provider_origin.override_value], Self]:
        """Replaces the active provider for `T` with a value provider.

        The replacement value is supplied at runtime through
        `container.set_value[T](...)` — the standard pattern for injecting
        pre-built test instances. `T` must already be registered and be
        Copyable.
        """
        _reject_override_missing[T, type_of(self)]()
        comptime assert conforms_to(T, Copyable), not_copyable_message[T, "value"]()
        return ProviderRegistry[ValueProvider[T, provider_origin.override_value], Self]()

    def override_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.override_factory], Self]:
        """Replaces the active provider for `T` with a factory provider.

        `T` must already be registered. With the default `transient` scope
        the factory runs once per resolution; `singleton`/`scoped` cache
        the product per owning context (requires `T` Copyable). Factories
        must not capture mutable state.
        """
        _reject_override_missing[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.override_factory], Self]()


    # --- third-party registration family (use_*) ---

    def use_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T, provider_origin.use_value], Self]:
        """Registers third-party `T` as a value provider.

        The `use_*` family registers types you do not own: external or
        third-party structs that cannot conform to `Injectable`.
        `use_value` has the same semantics as `register_value`: the
        compile-time registry records only the kind; the application
        supplies the value at runtime through `container.set_value[T](...)`.
        `T` must be Copyable because consumers receive copies of the stored
        value.
        """
        comptime assert conforms_to(T, Copyable), not_copyable_message[T, "value"]()
        return ProviderRegistry[ValueProvider[T, provider_origin.use_value], Self]()

    def use_provider[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.use_provider], Self]:
        """Registers third-party `T` with an explicit provider function.

        The third-party spelling of `register_factory`: `factory` owns
        construction of the external type. With the default `transient`
        scope the function runs once per resolution; `singleton` and
        `scoped` cache the product per owning context and hand out copies
        (which requires `T` to be Copyable). The function must not capture
        mutable state.
        """
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.use_provider], Self]()


# ===----------------------------------------------------------------------=== #
# Provider chain node
# ===----------------------------------------------------------------------=== #


struct ProviderRegistry[
    H: ProviderSpec,
    Rest: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
](ProviderChain, RuntimeChain, Defaultable, Movable, Deinitable):
    """One registered provider plus the rest of the registry."""

    var _head: Self.H
    var _rest: Self.Rest

    def __init__(out self):
        self._head = Self.H()
        self._rest = Self.Rest()

    def register[T: Movable & Deinitable, scope: provider_scope = provider_scope.transient](
        self,
    ) -> ProviderRegistry[ClassProvider[T, scope], Self] where not conforms_to(T, LinearService):
        """Registers `T` as a class provider; duplicates are rejected.

        The `where` clause routes `LinearService` conformers to the linear
        overload below (same reasoning as the empty registry's `register`).
        """
        _reject_duplicate[T, type_of(self)]()
        return ProviderRegistry[ClassProvider[T, scope], Self]()

    def register_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T], Self]:
        """Registers `T` as a value provider; duplicates are rejected."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_value[T]()
        return ProviderRegistry[ValueProvider[T], Self]()

    def register_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope], Self]:
        """Registers `T` as a factory provider; duplicates are rejected.

        With the default `transient` scope the factory runs once per
        resolution; `singleton` and `scoped` cache the product per owning
        context and hand out copies (requires `T` to be Copyable).
        """
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope], Self]()

    def use_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T, provider_origin.use_value], Self]:
        """Registers third-party `T` as a value provider; duplicates are
        rejected.

        Same semantics as `register_value`; see the empty registry's
        `use_value` for the third-party rationale.
        """
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_value[T]()
        return ProviderRegistry[ValueProvider[T, provider_origin.use_value], Self]()

    def use_provider[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.use_provider], Self]:
        """Registers third-party `T` with an explicit provider function;
        duplicates are rejected.

        Same semantics as `register_factory` (with the same scope
        parameter); see the empty registry's `use_provider` for the
        third-party rationale.
        """
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.use_provider], Self]()

    def register_alias[From: Movable & Deinitable, To: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[AliasProvider[From, To], Self]:
        """Registers `From` as an alias bound to the provider of `To`.

        Aliasing an already-registered type overrides it (last registration
        wins). The same validity checks as the empty registry apply.
        """
        _reject_bad_alias[From, To, type_of(self)]()
        return ProviderRegistry[AliasProvider[From, To], Self]()

    def register[T: LinearService](
        self,
    ) -> ProviderRegistry[LinearProvider[T], Self]:
        """Registers `T` as a linear service; duplicates are rejected.

        The linear overload of `register` on chained nodes: selected by the
        `T: LinearService` trait bound, disjoint from the regular overload
        through its `where not conforms_to(T, LinearService)` clause. `T`
        must carry the `mjdi_linear` annotation (see the empty registry's
        linear overload for the full contract).
        """
        reject_unannotated_linear[T]()
        _reject_duplicate_any[T, type_of(self)]()
        return ProviderRegistry[LinearProvider[T], Self]()

    # --- typed override family (P1-09) ---

    def override[T: Movable & Deinitable, scope: provider_scope = provider_scope.transient](
        self,
    ) -> ProviderRegistry[ClassProvider[T, scope, provider_origin.override_class], Self] where not conforms_to(T, LinearService):
        """Replaces the active provider for `T` with a class provider.

        `T` must already be registered (compile-time check; see the empty
        registry's `override` for the full semantics). The replacement
        provider wins every subsequent lookup; the replaced node remains
        part of the chain and its graph validation still holds.
        """
        _reject_override_missing[T, type_of(self)]()
        return ProviderRegistry[ClassProvider[T, scope, provider_origin.override_class], Self]()

    def override_value[T: Movable & Deinitable](
        self,
    ) -> ProviderRegistry[ValueProvider[T, provider_origin.override_value], Self]:
        """Replaces the active provider for `T` with a value provider
        (`T` must already be registered; supply the replacement value with
        `container.set_value[T](...)`)."""
        _reject_override_missing[T, type_of(self)]()
        _reject_non_copyable_value[T]()
        return ProviderRegistry[ValueProvider[T, provider_origin.override_value], Self]()

    def override_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.override_factory], Self]:
        """Replaces the active provider for `T` with a factory provider
        (`T` must already be registered)."""
        _reject_override_missing[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[FactoryProvider[T, factory, scope, provider_origin.override_factory], Self]()


    # --- keyed registration family (P2-01 / P2-02) ---

    def register_keyed[
        T: Movable & Deinitable,
        K: AnyType,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[KeyedClassProvider[T, K, scope], Self]:
        """Registers `T` as a class provider under key `K`; a duplicate of
        the (service, key) pair is rejected (MJDI-E004).

        See the empty registry's `register_keyed` for the full contract.
        """
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        return ProviderRegistry[KeyedClassProvider[T, K, scope], Self]()

    def register_keyed_value[T: Movable & Deinitable, K: AnyType](
        self,
    ) -> ProviderRegistry[KeyedValueProvider[T, K], Self]:
        """Registers `T` as a value provider under key `K`; duplicates
        are rejected and `T` must be Copyable.

        Supply the runtime value with
        `container.set_value[Keyed[T, K]](Keyed[T, K](value))`.
        """
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        _reject_non_copyable_value[T]()
        return ProviderRegistry[KeyedValueProvider[T, K], Self]()

    def register_keyed_factory[
        T: Movable & Deinitable,
        K: AnyType,
        factory: def() raises thin -> T,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[KeyedFactoryProvider[T, K, factory, scope], Self]:
        """Registers `T` as a factory provider under key `K`; duplicates
        are rejected (see the empty registry's spelling for the scope
        rules)."""
        _reject_reserved_key[K]()
        _reject_duplicate[Keyed[T, K], type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[KeyedFactoryProvider[T, K, factory, scope], Self]()

    # --- decorated registration family (P2-05) ---

    def register_decorated[
        T: Movable & Deinitable,
        D: ProviderDecorator,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[DecoratedProvider[ClassProvider[T, scope], D], Self]:
        """Registers `T` as a decorated class provider; duplicates are
        rejected (see the empty registry's `register_decorated`)."""
        _reject_duplicate[T, type_of(self)]()
        return ProviderRegistry[DecoratedProvider[ClassProvider[T, scope], D], Self]()

    def register_decorated_factory[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D: ProviderDecorator,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        DecoratedProvider[FactoryProvider[T, factory, scope], D], Self
    ]:
        """Registers `T` as a decorated factory provider; duplicates are
        rejected (see the empty registry's spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            DecoratedProvider[FactoryProvider[T, factory, scope], D], Self
        ]()

    # --- assisted registration (P2-07) ---

    def register_assisted[
        T: Movable & Deinitable,
        P: Movable & Deinitable,
        factory: def(P) raises thin -> T,
    ](
        self,
    ) -> ProviderRegistry[AssistedProvider[T, P, factory], Self]:
        """Registers `T` as an assisted service; duplicates are rejected
        (see the empty registry's spelling for the full contract)."""
        _reject_duplicate[T, type_of(self)]()
        return ProviderRegistry[AssistedProvider[T, P, factory], Self]()

    # --- declared-dependency factories (P2-12) ---

    def register_factory_with_deps[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D1: AnyType,
        D2: AnyType = NoDep,
        D3: AnyType = NoDep,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        FactoryProvider[T, factory, scope, provider_origin.register_factory, D1, D2, D3], Self
    ]:
        """Registers `T` as a factory with declared dependencies;
        duplicates are rejected (see the empty registry's spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            FactoryProvider[T, factory, scope, provider_origin.register_factory, D1, D2, D3],
            Self,
        ]()

    def use_provider_with_deps[
        T: Movable & Deinitable,
        factory: def() raises thin -> T,
        D1: AnyType,
        D2: AnyType = NoDep,
        D3: AnyType = NoDep,
        scope: provider_scope = provider_scope.transient,
    ](
        self,
    ) -> ProviderRegistry[
        FactoryProvider[T, factory, scope, provider_origin.use_provider, D1, D2, D3], Self
    ]:
        """Registers third-party `T` with a factory that declares its
        dependencies; duplicates are rejected (see the empty registry's
        spelling)."""
        _reject_duplicate[T, type_of(self)]()
        _reject_non_copyable_cached_factory[T, scope]()
        return ProviderRegistry[
            FactoryProvider[T, factory, scope, provider_origin.use_provider, D1, D2, D3],
            Self,
        ]()

    # --- static queries ---

    @staticmethod
    def provides[service: Movable & Deinitable]() -> Bool:
        comptime if Self.H.provides[service]():
            return True
        return chain_provides[Self.Rest, service]()

    @staticmethod
    def provides_any[service: AnyType]() -> Bool:
        comptime if H_provides_any[Self.H, service]():
            return True
        return chain_provides_any[Self.Rest, service]()

    @staticmethod
    def scope_of[service: Movable & Deinitable]() -> provider_scope:
        comptime if Self.H.provides[service]():
            return H_scope_via[Self.H, Self]()
        return chain_scope_of[Self.Rest, service]()

    @staticmethod
    def kind_of[service: Movable & Deinitable]() -> provider_kind:
        comptime if Self.H.provides[service]():
            return H_kind_via[Self.H]()
        return chain_kind_of[Self.Rest, service]()

    @staticmethod
    def alias_path_from[service: Movable & Deinitable, depth: Int]() -> String:
        comptime if Self.H.provides[service]():
            return H_alias_path[Self.H, Self, depth]()
        return chain_alias_path[Self.Rest, service, depth]()

    @staticmethod
    def keyed_names_for[service: AnyType]() -> String:
        comptime rest = Self.Rest.keyed_names_for[service]()
        comptime mine = Self.H.keyed_registration_for[service]()
        comptime if mine.byte_length() == 0:
            return String(comptime (rest))
        elif rest.byte_length() == 0:
            return String(comptime (mine))
        else:
            comptime joined = rest + ", " + mine
            return String(comptime (joined))

    @staticmethod
    def provide_all_into[service: Movable & Deinitable, C: ProviderContext](
        mut c: C, mut out: List[service]
    ) raises -> None:
        # Registration order: the tail (older registrations) resolves
        # first, then this node's contribution — the same order
        # `graph_nodes` renders.
        Self.Rest.provide_all_into[service, C](c, out)
        H_collect_base[Self.H, Self, service, C](c, out)
        return

    @staticmethod
    def count_base[service: AnyType]() -> Int:
        comptime if H_provides_base[Self.H, service]():
            return 1 + Self.Rest.count_base[service]()
        return Self.Rest.count_base[service]()

    @staticmethod
    def provide_assisted[
        service: Movable & Deinitable, P: Movable & Deinitable, C: ProviderContext
    ](mut c: C, var param: P) raises -> service:
        comptime if Self.H.provides[service]():
            return H_supply_assisted[Self.H, Self, service, P, C](c, param^)
        return Self.Rest.provide_assisted[service, P, C](c, param^)

    @staticmethod
    def provide[service: Movable & Deinitable, C: ProviderContext](mut c: C) raises -> service:
        comptime if Self.H.provides[service]():
            return H_supply[Self.H, Self, service, C](c)
        return chain_provide[service, C, Self.Rest](c)

    @staticmethod
    def validate_with[V: ProviderValidator]() -> None:
        H_check_unique[Self.H, Self.Rest]()
        H_validate[Self.H, Self, Self.Rest, V]()
        return chain_validate[Self.Rest, V]()

    @staticmethod
    def node_count() -> Int:
        return 1 + Self.Rest.node_count()

    @staticmethod
    def service_index[service: Movable & Deinitable]() -> Int:
        comptime if Self.H.provides[service]():
            return 0
        return 1 + Self.Rest.service_index[service]()

    @staticmethod
    def graph_nodes[Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        comptime rest = Self.Rest.graph_nodes[Q, G, fmt]()
        comptime mine = H_render_node[Self.H, Q, G, fmt]()
        comptime sep = graph_separator[fmt]()
        comptime if rest.byte_length() > 0 and mine.byte_length() > 0:
            return String(comptime (rest + sep + mine))
        return String(comptime (rest + mine))

    @staticmethod
    def graph_edges[Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        comptime rest = Self.Rest.graph_edges[Q, G, fmt]()
        comptime mine = H_render_dependencies[Self.H, Q, G, fmt]()
        comptime sep = graph_separator[fmt]()
        comptime if rest.byte_length() > 0 and mine.byte_length() > 0:
            return String(comptime (rest + sep + mine))
        return String(comptime (rest + mine))

    @staticmethod
    def explain_service[service: AnyType, Q: ProviderQueryable, G: GraphRenderer]() -> String:
        comptime if H_provides_any[Self.H, service]():
            return H_explain_service[Self.H, Q, G]()
        return Self.Rest.explain_service[service, Q, G]()

    # --- runtime slot access ---

    def slot_filled[service: Movable & Deinitable](self) -> Bool:
        comptime if Self.H.provides[service]():
            return self._head.slot_has_value()
        return self._rest.slot_filled[service]()

    def fill_slot[service: Movable & Deinitable](mut self, var instance: service) raises:
        comptime if Self.H.provides[service]():
            self._head.slot_fill[service](instance^)
        else:
            self._rest.fill_slot[service](instance^)

    def slot_copy[service: Movable & Deinitable](self) raises -> service:
        comptime if Self.H.provides[service]():
            return self._head.slot_copy[service]()
        return self._rest.slot_copy[service]()

    def clear_slots(mut self) -> None:
        self._head.slot_clear()
        self._rest.clear_slots()

    def mirror_value_slots(self, mut dst: Self) raises:
        self._head.mirror_slot_into(dst._head)
        self._rest.mirror_value_slots(dst._rest)

    def mirror_cached_slots(self, mut dst: Self) raises:
        self._head.mirror_cache_into(dst._head)
        self._rest.mirror_cached_slots(dst._rest)

    def describe_value_slots(self, mut report: String) -> Int:
        # Registration order: the tail (older registrations) reports first.
        comptime if Self.H.kind()._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
            var rest_missing = self._rest.describe_value_slots(report)
            if self._head.slot_has_value():
                report += String("  ") + Self.H.service_name() + String(": set\n")
                return rest_missing
            report += String("  ") + Self.H.service_name() + String(": MISSING\n")
            return rest_missing + 1
        return self._rest.describe_value_slots(report)

    def service_name_at(self, index: Int) -> String:
        if index == 0:
            return Self.H.service_name()
        return self._rest.service_name_at(index - 1)

    def collect_cached_services(mut self, mut names: List[String]) -> Int:
        comptime k = Self.H.kind()._get_enum_discriminant()
        comptime if (
            k == provider_kind.class_provider._get_enum_discriminant()
            or k == provider_kind.factory_provider._get_enum_discriminant()
            or k == provider_kind.alias_provider._get_enum_discriminant()
        ):
            if self._head.slot_has_value():
                names.append(Self.H.service_name())
                return 1 + self._rest.collect_cached_services(names)
        return self._rest.collect_cached_services(names)


# ===----------------------------------------------------------------------=== #
# Dispatch helpers (generic-parameter indirection)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def H_supply[H: ProviderSpec, Q: ProviderQueryable, service: Movable & Deinitable, C: ProviderContext](
    mut c: C
) raises -> service:
    """Supplies `service` from descriptor `H` using context `c`."""
    return H.supply_as[service, Q, C](c)



@inline(.always)
def H_provides_base[H: ProviderSpec, service: AnyType]() -> Bool:
    """Dispatches the multi-binding base query over a descriptor."""
    return H.provides_base[service]()


@inline(.always)
def H_supply_assisted[
    H: ProviderSpec, Q: ProviderQueryable, service: Movable & Deinitable, P: Movable & Deinitable, C: ProviderContext
](mut c: C, var param: P) raises -> service:
    """Constructs the assisted `service` from descriptor `H` with the
    runtime parameter `param` (P2-07). `H` must be the AssistedProvider
    serving `service` (the walk checked `provides` head-first)."""
    return H.supply_assisted[service, P, Q, C](c, param^)


@inline(.always)
def chain_provide_assisted[
    Q: ProviderChain, service: Movable & Deinitable, P: Movable & Deinitable, C: ProviderContext
](mut c: C, var param: P) raises -> service:
    """Dispatches the assisted construction over a chain type value."""
    return Q.provide_assisted[service, P, C](c, param^)


@inline(.always)
def H_collect_base[
    H: ProviderSpec, Q: ProviderQueryable, service: Movable & Deinitable, C: ProviderContext
](mut c: C, mut out: List[service]) raises -> None:
    """Appends `H`'s contribution to a multi-binding collection for
    `service` (a no-op for descriptors that do not serve it)."""
    comptime if H_provides_base[H, service]():
        var element = H.supply_base_as[service, Q, C](c)
        out.append(element^)
    return


@inline(.always)
def H_scope_via[H: ProviderSpec, Q: ProviderQueryable]() -> provider_scope:
    """The effective scope of `H`'s service within chain `Q`."""
    return H.resolve_scope[Q]()


@inline(.always)
def H_kind_via[H: ProviderSpec]() -> provider_kind:
    """The provider kind of `H`."""
    return H.kind()


@inline(.always)
def H_alias_path[H: ProviderSpec, Q: ProviderQueryable, depth: Int]() -> String:
    """The alias cycle path continuing from descriptor `H`."""
    return H.alias_cycle_path[Q, depth]()


@inline(.always)
def H_validate[H: ProviderSpec, Q: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
    """Validates descriptor `H`'s configuration with validator `V`.

    `Q` is the chain containing `H`; `rest` is the chain of providers
    registered before it (used by override descriptors to verify their
    target is registered).
    """
    return H.validate_with[Q, rest, V]()


@inline(.always)
def H_check_unique[H: ProviderSpec, Q: ProviderQueryable]() -> None:
    """Rejects providers in `Q` that duplicate `H`'s service."""
    return H.check_unique_against[Q]()


@inline(.always)
def H_render_node[H: ProviderSpec, Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
    """Renders descriptor `H`'s graph node through renderer `G`."""
    return H.render_node[Q, G, fmt]()


@inline(.always)
def H_render_dependencies[H: ProviderSpec, Q: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
    """Renders descriptor `H`'s dependency edges through renderer `G`."""
    return H.render_dependencies[Q, G, fmt]()


@inline(.always)
def H_explain_service[H: ProviderSpec, Q: ProviderQueryable, G: GraphRenderer]() -> String:
    """Renders descriptor `H`'s explanation fragments through renderer `G`."""
    comptime head = H.render_node[Q, G, graph_render.explain]()
    comptime deps = H.render_dependencies[Q, G, graph_render.explain]()
    comptime problems = H.render_problems[Q, G, graph_render.explain]()
    comptime with_deps = H_with_section[head, deps, "Dependencies"]()
    return String(H_with_section[with_deps, problems, "Validation problems"]())


@inline(.always)
def H_with_section[base: String, body: String, title: StaticString]() -> String:
    """Appends a `Title:` section with `body` when `body` is non-empty."""
    comptime if body.byte_length() == 0:
        return String(comptime (base))
    return String(comptime (base + "\n" + title + ":\n" + body))


# ===----------------------------------------------------------------------=== #
# Registry bundles (P2-08)
# ===----------------------------------------------------------------------=== #


def add_provider[
    H: ProviderSpec,
    R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
]() -> ProviderRegistry[H, R]:
    """The generic bundle-application primitive: extends ANY registry `R`
    with descriptor `H`, returning the extended chain.

    Reusable registry fragments ("bundles" / "modules") are generic
    functions that compose registrations over an arbitrary base — the
    collision policy is the ordinary duplicate-provider rule, enforced
    when the container validates the composed chain:

        def with_logging[R: ProviderChain & RuntimeChain & Defaultable
                         & Movable & Deinitable](
            base: R,
        ) -> ProviderRegistry[ClassProvider[Logger, provider_scope.transient], R]:
            return add_provider[ClassProvider[Logger, provider_scope.transient], R]()

        comptime app = with_logging(with_metrics(Registry()))

    The simplest bundle form needs no function at all — a named comptime
    fragment is itself reusable:

        comptime logging = Registry().register[Logger]()
        comptime app1 = (logging.register[UserService]())
        comptime app2 = (logging.register[ReportService]())

    Both forms are type-level and immutable: nothing is mutated, no
    runtime loading exists, and the composition order (base first,
    additions on top, in call order) is the registration order the graph
    reports.
    """
    return ProviderRegistry[H, R]()


@inline(.always)
def chain_alias_path[Q: ProviderQueryable, service: Movable & Deinitable, depth: Int]() -> String:
    """Follows the alias chain for `service` with a depth budget."""
    comptime if conforms_to(Q, ProviderQueryable):
        return Q.alias_path_from[service, depth]()
    return String("")


@inline(.always)
def _alias_target_kind_message[To: AnyType]() -> String:
    """Message for aliasing a non-class provider.

    Stable diagnostic ID: MJDI-E017 (see diagnostics/catalog.json); the
    validation-time variant in provider.mojo reports the same condition
    with the same ID.
    """
    comptime head = "mjdi: alias target '"
    comptime tail = (
        "' is not a class provider. Aliases bind to class providers only, "
        "which makes alias cycles impossible by construction."
        " [diagnostic MJDI-E017]"
    )
    return String(comptime (head + type_name[To]() + tail))


@inline(.always)
def _alias_cycle_path_diagnostic[From: AnyType, Q: ProviderQueryable, To: Movable & Deinitable]() -> String:
    """Builds the alias-cycle message from the computed path.

    Stable diagnostic ID: MJDI-E019 (see diagnostics/catalog.json); the
    validation-time variant in provider.mojo reports the same condition
    with the same ID.
    """
    comptime head = "mjdi: circular alias detected involving '"
    comptime mid = "'. Alias path: "
    comptime tail = (
        ". An alias must eventually resolve through a non-alias provider."
        " [diagnostic MJDI-E019]"
    )
    comptime path = chain_alias_path[Q, To, 32]()
    return String(comptime (head + type_name[From]() + mid + path + tail))
