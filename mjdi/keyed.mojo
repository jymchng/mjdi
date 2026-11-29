# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Named/keyed registrations (P2-01) and qualified dependencies (P2-02).
#
# One abstraction, several implementations: instead of one service type
# carrying two different providers (which the immutable registry would
# reject as a duplicate), each implementation is registered under a
# compile-time KEY. The (service, key) pair is itself a first-class type —
# `Keyed[T, K]` — so the existing registry machinery (duplicate detection,
# lookup dispatch, cache slots, graph validation) works unchanged for
# keyed registrations: the registry simply registers the wrapper type.
#
#     struct PrimaryDatabaseKey: pass
#     struct AnalyticsDatabaseKey: pass
#
#     comptime reg = (
#         Registry()
#         .register_keyed[Database, PrimaryDatabaseKey]()
#         .register_keyed[Database, AnalyticsDatabaseKey]()
#     )
#
#     struct ReportService(Injectable):
#         var db: Inject[Database, PrimaryDatabaseKey]
#
# Unkeyed registration remains `register[T]` — the default key — and
# plain `Inject[T]` still resolves it, so all pre-P2 code is unchanged:
# `Inject[T] == Inject[T, DefaultKey]` (verified by tests).
#
# `Keyed[T, K]` is a zero-cost wrapper: it carries the service instance
# and hands it back through `value()`/`unwrap()`; it is `Copyable`
# exactly when `T` is (the same rule every cached provider enforces).
#

from std.builtin.rebind import rebind_var

from .annotations import is_linear
from .errors import type_name
from .injectable import Injectable
from .lifecycle import InjectableLifecycle
from .provider import (
    EmptyChain,
    GraphRenderer,
    NoDep,
    ProviderContext,
    ProviderQueryable,
    ProviderSpec,
    ProviderValidator,
    chain_provides,
    graph_render,
    is_scoped_scope,
    is_singleton_scope,
    materialize,
    provider_kind,
    provider_origin,
    provider_scope,
)


# ===----------------------------------------------------------------------=== #
# Keys
# ===----------------------------------------------------------------------=== #


struct DefaultKey:
    """The implicit key of every unkeyed registration.

    `register[T]` registers `T` under `DefaultKey`; `Inject[T]` is
    `Inject[T, DefaultKey]`. The type is intentionally unusable as an
    explicit key: `register_keyed[T, DefaultKey]` is rejected at compile
    time (MJDI-E023) so the unkeyed spelling stays unambiguous.
    """
    pass


@inline(.always)
def is_default_key[K: AnyType]() -> Bool:
    """True when `K` is the implicit `DefaultKey`."""
    comptime if K == DefaultKey:
        return True
    return False


@inline(.always)
def qualified_name[T: AnyType, K: AnyType]() -> String:
    """Renders `T` qualified by key `K` (`'T' (key: 'K')`)."""
    comptime msg = (
        "'" + type_name[T]() + "' (key: '" + type_name[K]() + "')"
    )
    return msg


# ===----------------------------------------------------------------------=== #
# Keyed[T, K] — the (service, key) pair as a first-class type
# ===----------------------------------------------------------------------=== #


struct Keyed[T: Movable & Deinitable, K: AnyType](Movable, Deinitable):
    """The compile-time pairing of a service type with a registration key.

    A keyed registration provides `Keyed[T, K]`; resolving
    `Keyed[T, K]` hands back the wrapper, and `value()` (or the consuming
    `unwrap()`) yields the `T` instance. The wrapper carries no runtime
    state of its own — it is the type-level key that distinguishes two
    registrations of the same abstraction.

    Copyability follows the wrapped service: `Keyed[T, K]` can be copied
    exactly when `T` can, which is what singleton/scoped keyed providers
    require (consumers receive copies of the canonical instance).
    """

    var _value: Optional[Self.T]

    def __init__(out self, var value: Self.T):
        """Wraps `value` (the key is type-level only)."""
        self._value = Optional[Self.T](value^)

    def value(ref self) -> ref[self._value._value] Self.T:
        """Returns a reference to the wrapped service instance."""
        return self._value.value()

    def unwrap(mut self) -> Self.T:
        """Consumes the wrapper and returns the service instance."""
        var v = self._value.take()
        return v^

    def copied(self) -> Self where conforms_to(Self.T, Copyable):
        """Returns a copy of the wrapper (requires `T: Copyable`).

        The wrapper's copyability is the wrapped service's: copying
        re-wraps a copy of the instance (the same rule cached providers
        enforce before handing out copies).
        """
        return Keyed[Self.T, Self.K](self._value.value().copy())


# ===----------------------------------------------------------------------=== #
# Keyed diagnostics (stable IDs, see diagnostics/catalog.json)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def reserved_key_message[K: AnyType]() -> String:
    """The reserved-key diagnostic.

    Stable diagnostic ID: MJDI-E023 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: the key '"
        + type_name[K]()
        + "' is reserved: unkeyed registrations use it implicitly, so a "
        "keyed registration must name a distinct marker type. Declare an "
        "empty marker struct and pass it as the key parameter. "
        "[diagnostic MJDI-E023]"
    )
    return msg


@inline(.always)
def _reject_reserved_key[K: AnyType]() -> None:
    """Comptime guard: `DefaultKey` is reserved for unkeyed registrations."""
    comptime assert not is_default_key[K](), reserved_key_message[K]()


@inline(.always)
def duplicate_keyed_message[T: AnyType, K: AnyType]() -> String:
    """The duplicate-(service, key) diagnostic.

    Same condition as `duplicate_provider_message` (MJDI-E004); the keyed
    spelling names the offending key.
    """
    comptime msg = (
        "mjdi: duplicate provider registration for "
        + qualified_name[T, K]()
        + " — the (service, key) pair is already registered. Register "
        "additional implementations of the same abstraction under a "
        "different key. [diagnostic MJDI-E004]"
    )
    return msg


@inline(.always)
def missing_qualified_message[T: AnyType, K: AnyType]() -> String:
    """The missing-qualified-provider diagnostic.

    Stable diagnostic ID: MJDI-E021 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: no provider is registered for "
        + qualified_name[T, K]()
        + " — register it with Registry().register_keyed[T, K]() (or a "
        "keyed value/factory provider) before creating a Container. "
        "[diagnostic MJDI-E021]"
    )
    return msg


@inline(.always)
def not_copyable_keyed_message[T: AnyType, K: AnyType, kind: StaticString]() -> String:
    """The not-copyable diagnostic for keyed cached providers.

    Same condition as `not_copyable_message` (MJDI-E002); the keyed
    spelling names the (service, key) pair.
    """
    comptime msg = (
        "mjdi: "
        + kind
        + " provider for "
        + qualified_name[T, K]()
        + " requires the provided type to conform to Copyable because "
        "consumers receive copies of the canonical instance (Mojo value "
        "semantics). Make the type Copyable or use a transient provider."
        + " [diagnostic MJDI-E002]"
    )
    return msg


@inline(.always)
def scoped_from_container_keyed_message[T: AnyType, K: AnyType]() -> String:
    """The scoped-from-container diagnostic for keyed providers.

    Same condition as `scoped_from_container_message` (MJDI-R001); the
    keyed spelling names the (service, key) pair.
    """
    comptime msg = (
        "mjdi: keyed provider for "
        + qualified_name[T, K]()
        + " uses the scoped lifetime and can only be resolved through a "
        "Scope (obtain one with container.create_scope()), not directly "
        "from the container. [diagnostic MJDI-R001]"
    )
    return msg


@inline(.always)
def value_not_provided_keyed_message[T: AnyType, K: AnyType]() -> String:
    """The unset-value diagnostic for keyed value providers.

    Same condition as `value_not_provided_message` (MJDI-R002); the keyed
    spelling names the (service, key) pair.
    """
    comptime msg = (
        "mjdi: no runtime value was supplied for "
        + qualified_name[T, K]()
        + " — call container.set_value[Keyed[T, K]](Keyed[T, K](value)) "
        "before resolving it. [diagnostic MJDI-R002]"
    )
    return msg


@inline(.always)
def keyed_factory_failure_message[T: AnyType, K: AnyType](cause: String, operation: StaticString) -> String:
    """The keyed factory-failure diagnostic.

    Same condition as `factory_failure_message` (MJDI-R004); the keyed
    spelling names the (service, key) pair.
    """
    comptime head = (
        "mjdi: the factory function for "
        + qualified_name[T, K]()
        + " raised while "
    )
    return (
        head
        + String(operation)
        + String(". Underlying cause: ")
        + cause
        + String(
            "\n  Factories may raise; handle the error at the resolve site "
            "or fix the factory's unhandled condition. [diagnostic MJDI-R004]"
        )
    )


@inline(.always)
def _run_keyed_factory[T: Movable & Deinitable, factory: def() raises thin -> T, K: AnyType](
    operation: StaticString
) raises -> T:
    """Runs a keyed factory with the P0-08 error contract (factory failures
    preserve the root cause and name the service and key)."""
    try:
        return factory()
    except e:
        raise Error(keyed_factory_failure_message[T, K](String(e), operation))


# ===----------------------------------------------------------------------=== #
# KeyedClassProvider
# ===----------------------------------------------------------------------=== #


struct KeyedClassProvider[
    T: Movable & Deinitable,
    K: AnyType,
    scope: provider_scope,
](ProviderSpec):
    """Provides `Keyed[T, K]` by invoking `T`'s Injectable construction
    contract, then wrapping the instance.

    Runtime state: a singleton cache slot for `Keyed[T, K]`, used only
    when `scope` is `singleton` (or `scoped`, cached per owning scope).
    The service type `T` must conform to `Injectable` — the wrapper is
    constructed around the fully wired instance, so dependency wiring
    runs through the ordinary scanner over `T`'s fields.
    """

    var _cached: Optional[Keyed[Self.T, Self.K]]

    def __init__(out self):
        self._cached = Optional[Keyed[Self.T, Self.K]](None)

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        """True when this registration serves the unkeyed abstraction
        `U` — the multi-binding query (P2-03)."""
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        comptime if U == Self.T:
            return qualified_name[Self.T, Self.K]()
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        var wrapped = Self.supply_as[Keyed[Self.T, Self.K], chain, C](c)
        return rebind_var[U](wrapped.unwrap())

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime if is_singleton_scope[Self.scope]():
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "singleton keyed class"]()
            if c.has_singleton_slot[Keyed[Self.T, Self.K]]():
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
            else:
                var instance = c.construct_service[Self.T]()
                c.cache_singleton[Keyed[Self.T, Self.K]](Keyed[Self.T, Self.K](instance^))
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
        elif is_scoped_scope[Self.scope]():
            if not c.accepts_scoped():
                raise Error(scoped_from_container_keyed_message[Self.T, Self.K]())
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "scoped keyed class"]()
            if c.has_singleton_slot[Keyed[Self.T, Self.K]]():
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
            else:
                var instance = c.construct_service[Self.T]()
                c.cache_singleton[Keyed[Self.T, Self.K]](Keyed[Self.T, Self.K](instance^))
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
        else:
            var instance = c.construct_service[Self.T]()
            return rebind_var[U](Keyed[Self.T, Self.K](instance^))

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        # Validation-time guards (the reliable re-checks: registration-time
        # asserts do not fire for comptime registry chains).
        comptime assert not is_default_key[Self.K](), reserved_key_message[Self.K]()
        comptime if is_singleton_scope[Self.scope]():
            comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "singleton keyed class"]()
        comptime if is_scoped_scope[Self.scope]():
            comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "scoped keyed class"]()
        return V.validate_class[Self.T, materialize[Self.scope](), chain]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime assert not chain_provides[chain, Keyed[Self.T, Self.K]](), duplicate_keyed_message[Self.T, Self.K]()

    # --- runtime slot operations (the keyed singleton cache) ---

    def slot_has_value(self) -> Bool:
        return self._cached is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_fill type mismatch"
        self._cached = rebind_var[Optional[Keyed[Self.T, Self.K]]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._cached.value().copied())
        else:
            comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "singleton keyed class"]()

    def slot_clear(mut self) -> None:
        # Lifecycle notification before the canonical instance is dropped:
        # the wrapped service was constructed through the Injectable
        # contract, so both hooks apply to it.
        comptime if conforms_to(Self.T, InjectableLifecycle):
            if self._cached is not None:
                self._cached.value().value().pre_destruct()
        self._cached = Optional[Keyed[Self.T, Self.K]](None)

    def mirror_cache_into(self, mut dst: Self) raises:
        # P2-10 copy-inheritance (see ClassProvider's for the semantics).
        comptime if conforms_to(Self.T, Copyable):
            if self._cached is not None:
                dst._cached = Optional[Keyed[Self.T, Self.K]](
                    self._cached.value().copied()
                )

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Keyed[Self.T, Self.K]]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[provider_origin.register_keyed_class]()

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
            Keyed[Self.T, Self.K],
            materialize[provider_kind.class_provider](),
            materialize[Self.scope](),
            materialize[provider_origin.register_keyed_class](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        # Dependency edges come from the SERVICE type's Inject fields (the
        # wrapper has none), so the graph shows T's real dependencies.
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


# ===----------------------------------------------------------------------=== #
# KeyedValueProvider
# ===----------------------------------------------------------------------=== #


struct KeyedValueProvider[T: Movable & Deinitable, K: AnyType](ProviderSpec):
    """Provides `Keyed[T, K]` from a runtime value the application supplies
    through `container.set_value[Keyed[T, K]](Keyed[T, K](value))`.

    The type-level registry records the (service, key) kind; the value
    lives in the descriptor's runtime slot. `T` must be `Copyable` because
    consumers receive copies of the stored value.
    """

    var _value: Optional[Keyed[Self.T, Self.K]]

    def __init__(out self):
        self._value = Optional[Keyed[Self.T, Self.K]](None)

    def mirror_slot_into(self, mut dst: Self) raises:
        comptime if conforms_to(Self.T, Copyable):
            if self._value is not None:
                dst._value = Optional[Keyed[Self.T, Self.K]](self._value.value().copied())

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        comptime if U == Self.T:
            return qualified_name[Self.T, Self.K]()
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.value_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[provider_scope.transient]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        var wrapped = Self.supply_as[Keyed[Self.T, Self.K], chain, C](c)
        return rebind_var[U](wrapped.unwrap())

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        if not c.has_value_slot[Keyed[Self.T, Self.K]]():
            raise Error(value_not_provided_keyed_message[Self.T, Self.K]())
        return rebind_var[U](c.value_copy[Keyed[Self.T, Self.K]]())

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        # Validation-time guards (the reliable re-checks).
        comptime assert not is_default_key[Self.K](), reserved_key_message[Self.K]()
        comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "value"]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime assert not chain_provides[chain, Keyed[Self.T, Self.K]](), duplicate_keyed_message[Self.T, Self.K]()
        comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "value"]()

    def slot_has_value(self) -> Bool:
        return self._value is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_fill type mismatch"
        self._value = rebind_var[Optional[Keyed[Self.T, Self.K]]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._value.value().copied())
        else:
            comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "value"]()

    def slot_clear(mut self) -> None:
        # Value slots hold configuration, not lifecycle state; they survive
        # close_scope and are replaced only by set_value. No lifecycle
        # notification: mjdi never constructs value-provider values.
        return

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Keyed[Self.T, Self.K]]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[provider_origin.register_keyed_value]()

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
            Keyed[Self.T, Self.K],
            materialize[provider_kind.value_provider](),
            materialize[provider_scope.transient](),
            materialize[provider_origin.register_keyed_value](),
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
            Keyed[Self.T, Self.K],
            materialize[provider_kind.value_provider](),
            materialize[provider_scope.transient](),
            EmptyChain,
            chain,
            fmt,
        ]()


# ===----------------------------------------------------------------------=== #
# KeyedFactoryProvider
# ===----------------------------------------------------------------------=== #


struct KeyedFactoryProvider[
    T: Movable & Deinitable,
    K: AnyType,
    factory: def() raises thin -> T,
    scope: provider_scope,
](ProviderSpec):
    """Provides `Keyed[T, K]` by invoking a compile-time registered factory
    returning a `T`, then wrapping the product.

    With the `transient` scope (the default) the factory runs once per
    resolution; `singleton`/`scoped` cache the wrapped canonical product
    per owning context and hand out copies (which requires `T` to be
    `Copyable`). The factory's declared dependencies (P2-12) participate
    in graph validation exactly like the unkeyed spelling's.
    """

    var _cached: Optional[Keyed[Self.T, Self.K]]

    def __init__(out self):
        self._cached = Optional[Keyed[Self.T, Self.K]](None)

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return U == Keyed[Self.T, Self.K]

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return U == Self.T

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        comptime if U == Self.T:
            return qualified_name[Self.T, Self.K]()
        return String("")

    @staticmethod
    def kind() -> provider_kind:
        return materialize[provider_kind.factory_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        return materialize[Self.scope]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime assert not chain_provides[chain, Keyed[Self.T, Self.K]](), duplicate_keyed_message[Self.T, Self.K]()

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        # Validation-time guards (the reliable re-checks).
        comptime assert not is_default_key[Self.K](), reserved_key_message[Self.K]()
        comptime if is_singleton_scope[Self.scope]():
            comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "singleton keyed factory"]()
        comptime if is_scoped_scope[Self.scope]():
            comptime assert conforms_to(Self.T, Copyable), not_copyable_keyed_message[Self.T, Self.K, "scoped keyed factory"]()
        return V.validate_class[Self.T, materialize[Self.scope](), chain]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        var wrapped = Self.supply_as[Keyed[Self.T, Self.K], chain, C](c)
        return rebind_var[U](wrapped.unwrap())

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime if is_singleton_scope[Self.scope]():
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "singleton keyed factory"]()
            if c.has_singleton_slot[Keyed[Self.T, Self.K]]():
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
            else:
                c.note_factory_run[Self.T]()
                var instance = _run_keyed_factory[Self.T, Self.factory, Self.K](
                    "constructing the singleton canonical instance"
                )
                c.cache_singleton[Keyed[Self.T, Self.K]](Keyed[Self.T, Self.K](instance^))
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
        elif is_scoped_scope[Self.scope]():
            if not c.accepts_scoped():
                raise Error(scoped_from_container_keyed_message[Self.T, Self.K]())
            comptime if not conforms_to(Self.T, Copyable):
                comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "scoped keyed factory"]()
            if c.has_singleton_slot[Keyed[Self.T, Self.K]]():
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
            else:
                c.note_factory_run[Self.T]()
                var instance = _run_keyed_factory[Self.T, Self.factory, Self.K](
                    "constructing the scoped canonical instance"
                )
                c.cache_singleton[Keyed[Self.T, Self.K]](Keyed[Self.T, Self.K](instance^))
                return rebind_var[U](c.singleton_copy[Keyed[Self.T, Self.K]]())
        else:
            c.note_factory_run[Self.T]()
            var instance = _run_keyed_factory[Self.T, Self.factory, Self.K](
                "resolving the transient instance"
            )
            return rebind_var[U](Keyed[Self.T, Self.K](instance^))

    def slot_has_value(self) -> Bool:
        return self._cached is not None

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_fill type mismatch"
        self._cached = rebind_var[Optional[Keyed[Self.T, Self.K]]](Optional[U](instance^))

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert U == Keyed[Self.T, Self.K], "mjdi internal: slot_copy type mismatch"
        comptime if conforms_to(Self.T, Copyable):
            return rebind_var[U](self._cached.value().copied())
        else:
            comptime assert False, not_copyable_keyed_message[Self.T, Self.K, "singleton keyed factory"]()

    def slot_clear(mut self) -> None:
        comptime if conforms_to(Self.T, InjectableLifecycle):
            if self._cached is not None:
                self._cached.value().value().pre_destruct()
        self._cached = Optional[Keyed[Self.T, Self.K]](None)

    def mirror_cache_into(self, mut dst: Self) raises:
        # P2-10 copy-inheritance (see ClassProvider's for the semantics).
        comptime if conforms_to(Self.T, Copyable):
            if self._cached is not None:
                dst._cached = Optional[Keyed[Self.T, Self.K]](
                    self._cached.value().copied()
                )

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Keyed[Self.T, Self.K]]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[provider_origin.register_keyed_factory]()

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
            Keyed[Self.T, Self.K],
            materialize[provider_kind.factory_provider](),
            materialize[Self.scope](),
            materialize[provider_origin.register_keyed_factory](),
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
            Keyed[Self.T, Self.K],
            materialize[provider_kind.factory_provider](),
            materialize[Self.scope](),
            EmptyChain,
            chain,
            fmt,
        ]()


# ===----------------------------------------------------------------------=== #
# Keyed-registration hint walk (chain query)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def chain_keyed_hint[chain: ProviderQueryable, service: AnyType]() -> String:
    """Dispatches the keyed-registrations hint over a chain type value."""
    return chain.keyed_names_for[service]()
