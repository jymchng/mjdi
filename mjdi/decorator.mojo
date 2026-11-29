# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Provider decorators (P2-05): composable cross-cutting wrappers around
# provider resolution — metrics, tracing, caching, validation,
# instrumentation — WITHOUT the core library embedding any of them.
#
# A decorator is a compile-time configured type conforming to
# `ProviderDecorator`: three static hook methods that fire around the
# wrapped provider's resolution:
#
#     struct CountingDecorator(ProviderDecorator):
#         @staticmethod
#         def resolution_started[C: ProviderContext](mut c: C) raises -> None:
#             ...  # before the wrapped resolution runs
#         @staticmethod
#         def resolution_succeeded[C: ProviderContext](mut c: C) raises -> None:
#             ...  # after it produced an instance
#         @staticmethod
#         def resolution_failed[C: ProviderContext](mut c: C, cause: String) raises -> None:
#             ...  # after it raised (the error still propagates)
#
#     comptime reg = (
#         Registry()
#         .register_decorated[UserService, CountingDecorator]()
#     )
#
# Design decisions (see docs/provider-decorators.md for the full note):
#
# - Hooks are COMPILE-TIME dispatch (a decorator type parameter of the
#   descriptor) and carry no state of their own — mjdi keeps the runtime
#   footprint rule. Stateful decoration routes its state through the
#   registry: resolve a metrics sink service from the hook's `c`
#   argument (the resolver), or store counters in a value provider.
# - The decorator never sees or holds the service instance: ownership,
#   destruction, and lifetime stay with the wrapped provider exactly
#   (identity of the returned value is the wrapped provider's).
# - `resolution_*` fire around EVERY resolution call — cache hits
#   included, because a hit still goes through the provider's supply
#   path. To observe only fresh constructions, use the tracing /
#   statistics specializations instead.
# - Failure propagation: the wrapped provider's error propagates
#   unchanged after the failed hook runs — decoration never swallows.
# - Ordering and nesting are explicit: nesting decorators composes the
#   wrappers inside-out (the innermost `register_decorated` call wraps
#   the provider; each outer decorator wraps the previous wrapper), so
#   `started` hooks fire outermost-first and `succeeded` innermost-first.
# - Decorated providers keep the wrapped provider's type information,
#   kind, lifetime, dependencies, and graph node — the graph export is
#   unchanged (decoration is resolution behavior, not graph shape).
#

from std.builtin.rebind import rebind_var

from .annotations import is_linear
from .errors import type_name
from .injectable import Injectable
from .lifecycle import InjectableLifecycle
from .provider import (
    EmptyChain,
    GraphRenderer,
    ProviderContext,
    ProviderQueryable,
    ProviderSpec,
    ProviderValidator,
    graph_render,
    materialize,
    provider_kind,
    provider_origin,
    provider_scope,
)


trait ProviderDecorator:
    """Cross-cutting behavior around a provider's resolution (P2-05).

    Implementations are compile-time configured types (no runtime state
    of their own); hooks receive the resolution context `c` — which is
    the active resolver — so a decorator can resolve its own
    dependencies (a metrics sink, a tracing collector) exactly like any
    other consumer.
    """

    @staticmethod
    def resolution_started[C: ProviderContext](mut c: C) raises -> None:
        """Fires before the wrapped provider resolves. Default: no-op."""
        return

    @staticmethod
    def resolution_succeeded[C: ProviderContext](mut c: C) raises -> None:
        """Fires after the wrapped provider produced an instance.
        Default: no-op."""
        return

    @staticmethod
    def resolution_failed[C: ProviderContext](mut c: C, cause: String) raises -> None:
        """Fires after the wrapped provider raised (the error still
        propagates unchanged). Default: no-op."""
        return


@inline(.always)
def _decorator_started[D: ProviderDecorator, C: ProviderContext](mut c: C) raises -> None:
    """Dispatches the started hook (indirection for the same
    Self-referencing comptime-condition discipline the chain uses)."""
    D.resolution_started[C](c)


@inline(.always)
def _decorator_succeeded[D: ProviderDecorator, C: ProviderContext](mut c: C) raises -> None:
    """Dispatches the succeeded hook."""
    D.resolution_succeeded[C](c)


@inline(.always)
def _decorator_failed[D: ProviderDecorator, C: ProviderContext](mut c: C, cause: String) raises -> None:
    """Dispatches the failed hook (the error propagates after it)."""
    D.resolution_failed[C](c, String(cause))


struct DecoratedProvider[
    H: ProviderSpec,
    D: ProviderDecorator,
](ProviderSpec):
    """Wraps provider `H` with decorator `D` (P2-05).

    Every query (service type, kind, lifetime, dependencies, graph node)
    delegates to the wrapped provider; only resolution gains the
    `resolution_started` / `resolution_succeeded` / `resolution_failed`
    hooks. The wrapper carries no runtime state of its own.
    """

    var _inner: Self.H

    def __init__(out self):
        self._inner = Self.H()

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        return H_provides[Self.H, U]()

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        return H_provides_any[Self.H, U]()

    @staticmethod
    def provides_base[U: AnyType]() -> Bool:
        return H_provides_base[Self.H, U]()

    @staticmethod
    def keyed_registration_for[U: AnyType]() -> String:
        return Self.H.keyed_registration_for[U]()

    @staticmethod
    def kind() -> provider_kind:
        return H_kind[Self.H]()

    @staticmethod
    def scope_of() -> provider_scope:
        return H_scope[Self.H]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        return H_resolve_scope[Self.H, chain]()

    @staticmethod
    def alias_cycle_path[chain: ProviderQueryable, depth: Int]() -> String:
        return H_alias_cycle_path[Self.H, chain, depth]()

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        return Self.H.validate_with[chain, rest, V]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        return Self.H.check_unique_against[chain]()

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        _decorator_started[Self.D, C](c)
        # Note on error propagation: the caught error is re-raised with
        # its message preserved verbatim (Mojo errors carry messages, not
        # identity) after the failed hook runs — decoration never
        # swallows failures. The re-raise deliberately constructs a new
        # `Error` with the identical text: re-raising the caught value
        # from this instantiation context triggers a compiler crash on
        # Mojo 1.2.0 (2016d0cd), verified by experiments/exp_p2_ice.mojo.
        try:
            var instance = H_supply[Self.H, chain, U, C](c)
            _decorator_succeeded[Self.D, C](c)
            return instance^
        except e:
            _decorator_failed[Self.D, C](c, String(e))
            raise Error(String(e))

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        _decorator_started[Self.D, C](c)
        try:
            var instance = H_supply_base[Self.H, chain, U, C](c)
            _decorator_succeeded[Self.D, C](c)
            return instance^
        except e:
            _decorator_failed[Self.D, C](c, String(e))
            raise Error(String(e))

    # --- runtime slot operations (delegate to the wrapped provider) ---

    def slot_has_value(self) -> Bool:
        return self._inner.slot_has_value()

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        self._inner.slot_fill[U](instance^)

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        return self._inner.slot_copy[U]()

    def slot_clear(mut self) -> None:
        self._inner.slot_clear()

    def mirror_slot_into(self, mut dst: Self) raises:
        self._inner.mirror_slot_into(dst._inner)

    def mirror_cache_into(self, mut dst: Self) raises:
        self._inner.mirror_cache_into(dst._inner)

    # --- graph-introspection surface (delegate to the wrapped provider) ---

    @staticmethod
    def service_name() -> String:
        return H_service_name[Self.H]()

    @staticmethod
    def registration() -> provider_origin:
        return H_registration[Self.H]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return H_service_copyable[Self.H]()

    @staticmethod
    def service_is_linear() -> Bool:
        return H_service_linear[Self.H]()

    @staticmethod
    def alias_target_name() -> String:
        return H_alias_target[Self.H]()

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return H_render_node[Self.H, chain, G, fmt]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return H_render_dependencies[Self.H, chain, G, fmt]()

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return H_render_problems[Self.H, chain, G, fmt]()


# ===----------------------------------------------------------------------=== #
# Dispatch helpers (generic-parameter indirection — the same discipline
# every other chain walk uses: comptime conditions on Self parameters can
# mis-evaluate on the target compiler, so every delegation routes through
# a free function with explicit parameters)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def H_provides[H: ProviderSpec, U: Movable & Deinitable]() -> Bool:
    return H.provides[U]()


@inline(.always)
def H_provides_any[H: ProviderSpec, U: AnyType]() -> Bool:
    return H.provides_any[U]()


@inline(.always)
def H_provides_base[H: ProviderSpec, U: AnyType]() -> Bool:
    return H.provides_base[U]()


@inline(.always)
def H_kind[H: ProviderSpec]() -> provider_kind:
    return H.kind()


@inline(.always)
def H_scope[H: ProviderSpec]() -> provider_scope:
    return H.scope_of()


@inline(.always)
def H_resolve_scope[H: ProviderSpec, chain: ProviderQueryable]() -> provider_scope:
    return H.resolve_scope[chain]()


@inline(.always)
def H_alias_cycle_path[H: ProviderSpec, chain: ProviderQueryable, depth: Int]() -> String:
    return H.alias_cycle_path[chain, depth]()


@inline(.always)
def H_supply[H: ProviderSpec, chain: ProviderQueryable, U: Movable & Deinitable, C: ProviderContext](mut c: C) raises -> U:
    return H.supply_as[U, chain, C](c)


@inline(.always)
def H_supply_base[H: ProviderSpec, chain: ProviderQueryable, U: Movable & Deinitable, C: ProviderContext](mut c: C) raises -> U:
    return H.supply_base_as[U, chain, C](c)


@inline(.always)
def H_service_name[H: ProviderSpec]() -> String:
    return H.service_name()


@inline(.always)
def H_registration[H: ProviderSpec]() -> provider_origin:
    return H.registration()


@inline(.always)
def H_service_copyable[H: ProviderSpec]() -> Bool:
    return H.service_is_copyable()


@inline(.always)
def H_service_linear[H: ProviderSpec]() -> Bool:
    return H.service_is_linear()


@inline(.always)
def H_alias_target[H: ProviderSpec]() -> String:
    return H.alias_target_name()


@inline(.always)
def H_render_node[H: ProviderSpec, chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
    return H.render_node[chain, G, fmt]()


@inline(.always)
def H_render_dependencies[H: ProviderSpec, chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
    return H.render_dependencies[chain, G, fmt]()


@inline(.always)
def H_render_problems[H: ProviderSpec, chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
    return H.render_problems[chain, G, fmt]()
