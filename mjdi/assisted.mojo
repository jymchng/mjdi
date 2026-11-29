# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Assisted injection (P2-07): runtime construction parameters for
# services whose other dependencies stay registered in the Registry.
#
# The graph's dependencies remain compile-time declarations; the runtime
# parameter is EXPLICIT and flows by value through one API call — never
# through hidden registry state:
#
#     struct ConnectionString(Copyable, Movable, Deinitable):
#         var url: String
#         def __init__(out self, url: String):
#             self.url = url
#
#     struct ReportService(Injectable):
#         var repository: Inject[ReportRepository]   # graph dependency
#         var connection: ConnectionString           # runtime parameter
#
#     def make_report(cfg: ConnectionString) raises -> ReportService:
#         # The user owns construction with the parameter; mjdi wires the
#         # graph dependencies afterwards.
#         return ReportService(cfg)
#
#     comptime reg = (
#         Registry()
#         .register[ReportRepository]()
#         .register_assisted[ReportService, ConnectionString, make_report]()
#     )
#
#     def main() raises:
#         var app = Container[type_of(reg)]()
#         var service = app.assisted[ReportService](ConnectionString("postgres://..."))
#
# Rules (test-pinned):
#
# - The graph dependencies (`Inject` fields) are validated at compile
#   time exactly like a class provider's and are resolved through the
#   container after the factory constructs the instance.
# - The factory receives ONLY the runtime parameter; it must not (and
#   cannot) capture mutable state (it is a thin function pointer).
# - `post_construct` runs after dependency wiring, on the fully
#   constructed service (the same hook ordering as class providers).
# - Assisted services are transient by construction: the parameter is
#   per-call, so every call constructs a fresh instance.
# - `resolve[T]()` on an assisted service is a compile error (MJDI-E026):
#   the parameter is mandatory, so resolution cannot bypass it.
# - The parameter is never stored in the container: it flows by value
#   from the `assisted[T](param)` call through the factory into the
#   instance.
# - Factory failures propagate under the P0-08 error contract (MJDI-R004
#   — the cause is preserved verbatim).
#
# Design note (compiler evidence): the first implementation populated a
# designated `Assisted[P]` field through reflection after construction;
# that field-write path triggers an internal compiler error on
# Mojo 1.2.0 (2016d0cd) whenever the service's dependency graph resolves
# a factory or decorated provider (reproduced in
# experiments/exp_p2_ice.mojo). The factory-based design keeps every P2
# requirement with the same compile-time validation and explicit
# parameter flow, and works on the verified toolchain.
#

from std.builtin.rebind import rebind_var
from std.os import abort
from std.reflection import reflect

from .dependency_scanner import populate_inject_fields
from .errors import duplicate_provider_message, factory_failure_message, type_name
from .injectable import Injectable
from .lifecycle import InjectableLifecycle
from .provider import (
    EmptyChain,
    GraphRenderer,
    ProviderContext,
    ProviderQueryable,
    ProviderSpec,
    ProviderValidator,
    chain_provides,
    graph_render,
    materialize,
    provider_kind,
    provider_origin,
    provider_scope,
)


# ===----------------------------------------------------------------------=== #
# The assisted parameter holder (recommended field type)
# ===----------------------------------------------------------------------=== #


struct Assisted[P: Movable & Deinitable](Defaultable, Movable, Deinitable):
    """A service field holding a runtime construction parameter.

    `Assisted[P]` is deliberately NOT a `ResolvableField`: the scanner
    never resolves it (it has no provider), and graph validation skips
    it (it is not a dependency). The assisted FACTORY constructs the
    service and populates it (typically through the service's own
    constructor); application code reads the parameter with `value()`:

        self.connection.value().url

    Reading `value()` on a field that was never populated aborts with
    the unresolved-marker discipline (MJDI-A002) — the same guarantee
    `Inject` gives for dependencies.
    """

    var _slot: Optional[Self.P]

    def __init__(out self):
        """Constructs an unpopulated parameter slot."""
        self._slot = Optional[Self.P](None)

    def __init__(out self, var value: Self.P):
        """Constructs a populated slot (used by the service's own
        constructor)."""
        self._slot = Optional[Self.P](value^)

    def value(ref self) -> ref[self._slot._value] Self.P:
        """Returns a reference to the runtime parameter.

        Aborts when the service was constructed without the parameter
        (MJDI-A002).
        """
        if not self._slot.__bool__():
            abort(unpopulated_assisted_message[Self.P]())
        return self._slot.value()


@inline(.always)
def unpopulated_assisted_message[P: AnyType]() -> String:
    """The unpopulated assisted-parameter diagnostic.

    Stable diagnostic ID: MJDI-A002 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: the Assisted['"
        + type_name[P]()
        + "'] field was never populated. Construct the service through "
        "container.assisted[T](param) so the runtime parameter is "
        "supplied; the field is not an ordinary Inject dependency and "
        "has no provider. [diagnostic MJDI-A002]"
    )
    return msg


# ===----------------------------------------------------------------------=== #
# Assisted diagnostics
# ===----------------------------------------------------------------------=== #


@inline(.always)
def assisted_requires_injectable_message[T: AnyType]() -> String:
    """The assisted-non-Injectable diagnostic (MJDI-E024).

    The factory constructs the instance, so `Injectable` is not required
    for the construction itself — but the post-wiring contract
    (`post_construct` participation and the documented construction
    ordering) expects it, and this diagnostic keeps that contract
    explicit.
    """
    comptime msg = (
        "mjdi: assisted service '"
        + type_name[T]()
        + "' does not conform to the Injectable trait. Assisted services "
        "are wired through the same dependency population contract as "
        "class providers after their factory constructs them; conform the "
        "struct to Injectable or register it as a plain factory provider "
        "instead. [diagnostic MJDI-E024]"
    )
    return msg


@inline(.always)
def assisted_resolve_rejected_message[T: AnyType]() -> String:
    """The resolve-on-assisted diagnostic (MJDI-E026)."""
    comptime msg = (
        "mjdi: '"
        + type_name[T]()
        + "' is registered as an assisted service and cannot be resolved "
        "with resolve[T]() — its runtime construction parameter is "
        "mandatory. Construct it with container.assisted[T](param). "
        "[diagnostic MJDI-E026]"
    )
    return msg


@inline(.always)
def _run_assisted_factory[
    T: Movable & Deinitable,
    P: Movable & Deinitable,
    factory: def(P) raises thin -> T,
](var param: P) raises -> T:
    """Runs the assisted factory with the P0-08 error contract (factory
    failures preserve the root cause, MJDI-R004)."""
    try:
        return factory(param)  # `param` is an owned argument already; the
        # call borrows it, so a `^` transfer would be a no-op warning.
    except e:
        raise Error(factory_failure_message[T](String(e), "constructing the assisted instance"))


# ===----------------------------------------------------------------------=== #
# AssistedProvider descriptor
# ===----------------------------------------------------------------------=== #


struct AssistedProvider[
    T: Movable & Deinitable,
    Param: Movable & Deinitable,
    factory: def(Param) raises thin -> T,
](ProviderSpec):
    """Provides `T` through an explicit factory that receives the runtime
    construction parameter:

    - the factory constructs the instance (the user owns construction
      with the parameter — typically calling the service's own
      constructor);
    - mjdi then resolves the service's declared `Inject` dependencies
      through the active resolver (the compile-time validated graph);
    - `post_construct` runs on the fully wired instance.

    Assisted services are transient by construction; the descriptor has
    no runtime cache slot.
    """

    def __init__(out self):
        pass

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
        return materialize[provider_kind.assisted_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        return materialize[provider_scope.transient]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        return materialize[provider_scope.transient]()

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime assert False, assisted_resolve_rejected_message[Self.T]()

    @staticmethod
    def supply_base_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        comptime assert False, assisted_resolve_rejected_message[Self.T]()

    @staticmethod
    def supply_assisted[
        U: Movable & Deinitable, P: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext
    ](mut c: C, var param: P) raises -> U:
        """The assisted construction entry point: runs the factory with
        the runtime parameter, then wires the service's declared
        dependencies through the resolver and runs `post_construct`.

        The parameter type is checked at compile time: the rebind below
        fails compilation when the requested parameter does not match
        the registration's parameter type.
        """
        var param_value = rebind_var[Self.Param](param^)
        var instance = _run_assisted_factory[Self.T, Self.Param, Self.factory](param_value^)
        populate_inject_fields[Self.T, C](instance, c)
        comptime if conforms_to(Self.T, InjectableLifecycle):
            instance.post_construct()
        return rebind_var[U](instance^)

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        # The graph declarations of an assisted service are validated
        # exactly like a transient class provider's (missing providers,
        # cycles, lifetime rules).
        comptime assert conforms_to(Self.T, Injectable), assisted_requires_injectable_message[Self.T]()
        return V.validate_class[Self.T, materialize[provider_scope.transient](), chain]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        comptime assert not chain_provides[chain, Self.T](), duplicate_provider_message[Self.T]()

    # --- runtime slot operations (assisted services are never cached) ---

    def slot_has_value(self) -> Bool:
        return False

    def slot_fill[U: Movable & Deinitable](mut self, var instance: U) raises:
        comptime assert False, "mjdi internal: assisted providers have no runtime slot"

    def slot_copy[U: Movable & Deinitable](self) raises -> U:
        comptime assert False, "mjdi internal: assisted providers have no runtime slot"

    def slot_clear(mut self) -> None:
        return

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        return type_name[Self.T]()

    @staticmethod
    def registration() -> provider_origin:
        return materialize[provider_origin.register_assisted]()

    @staticmethod
    def service_is_copyable() -> Bool:
        return conforms_to(Self.T, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        return False

    @staticmethod
    def alias_target_name() -> String:
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.T,
            materialize[provider_kind.assisted_provider](),
            materialize[provider_scope.transient](),
            materialize[provider_origin.register_assisted](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_dependencies[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        # The Inject fields are real graph edges; the runtime parameter
        # is NOT a graph edge (it has no provider).
        return G.render_dependencies[
            Self.T,
            materialize[provider_kind.assisted_provider](),
            EmptyChain,
            chain,
            fmt,
        ]()

    @staticmethod
    def render_problems[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_problems[
            Self.T,
            materialize[provider_kind.assisted_provider](),
            materialize[provider_scope.transient](),
            EmptyChain,
            chain,
            fmt,
        ]()
