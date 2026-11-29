# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Linear services: construction-in-place, single use, explicit destruction.
#
# A linear service is a struct that opts out of `Movable` and `Deinitable`
# (the Mojo linear-type pattern) and is annotated with `mjdi_linear`. Because
# a linear value can be neither copied nor moved, it cannot flow through the
# regular resolution machinery — every regular provider hands the instance
# out by value, and every regular lifetime caches or copies it. Linear
# services get their own, deliberately narrower contract:
#
# - **Registration** — the linear overload of `Registry.register[T]()`,
#   selected by the `LinearService` trait bound (the regular overloads keep
#   provable disjointness through their `Movable & Deinitable` bounds, which
#   linear types fail outright, so no dedicated method name exists). Linear
#   providers have exactly one lifetime: constructed fresh for every use (the
#   linear analogue of `transient`). Singleton, scoped, value, factory, and
#   alias registration paths reject linear types at the type-system level,
#   because their `Movable & Deinitable` bounds exclude them outright.
# - **Construction** — `LinearService.__init__(out self, mut resolver)`, the
#   resolver-taking constructor overload the trait requires, constructs the
#   instance *in place* (no move, no copy). The recommended implementation is
#   the `Injectable`-analogue two-phase shape: initialize every field by
#   hand, then call `self.populate_fields[R](r)` inside a `try` whose
#   `except` destroys the half-wired instance (`self^.destroy()`) before
#   re-raising — the linear error-path discipline. `populate_fields` runs on
#   the receiver (a `mut` method — the linear value never escapes into a
#   generic callee). The trait cannot provide the resolver constructor
#   itself as a default implementation on the current compiler — a
#   trait-default body cannot default-initialize an explicitly-destroyed
#   `Self` — so each linear service spells its construction out explicitly,
#   which is consistent with the explicit-destruction philosophy of linear
#   types.
# - **Use** — `container.resolve[T](visitor)` — the visitor overload of
#   `resolve` — constructs the service, lends it to `visitor` exactly once
#   (borrowed; the visitor receives it by immutable reference because linear
#   values cannot be transferred), and then invokes the service's
#   `destroy(deinit self)` method — the explicit destruction a linear type
#   requires. The value-returning `resolve[T]()` overload is not callable
#   for linear types (its `Movable & Deinitable` bounds exclude them by
#   design).
# - **Destruction** — required by the `LinearService` trait. The compiler
#   never deinitializes a linear type implicitly, so `destroy` is the only
#   sanctioned release path, and it runs immediately after the visitor
#   returns.
#
# The provider descriptor `LinearProvider[T]` participates in the registry
# chain like any other descriptor: it answers introspection queries, runs
# graph validation for the linear service's own `Inject` dependencies, and
# reports the `transient`-equivalent lifetime ("constructed per use").
#

from std.builtin.rebind import rebind
from std.reflection import reflect

from .annotations import is_linear
from .errors import (
    duplicate_provider_message,
    linear_missing_annotation_message,
    linear_supply_unreachable_message,
    type_name,
)
from .inject import ResolvableField
from .provider import (
    DependencyResolver,
    EmptyChain,
    GraphRenderer,
    ProviderContext,
    ProviderQueryable,
    ProviderSpec,
    ProviderValidator,
    chain_provides_any,
    graph_render,
    provider_kind,
    provider_origin,
    provider_scope,
)


# ===----------------------------------------------------------------------=== #
# The linear service contract
# ===----------------------------------------------------------------------=== #


trait LinearService(Defaultable):
    """The contract a linear service conforms to.

    Requirements:

    - the struct is annotated with `@__annotation(mjdi_linear)`,
    - the struct is default-constructible (`LinearService` extends
      `Defaultable`; `Inject` fields are default-constructed unresolved),
    - `__init__(out self, mut resolver)` — the resolver-taking constructor
      overload — constructs the instance in place, resolving declared
      dependencies. It is a required method (no trait-default
      implementation: a trait-default body cannot default-initialize an
      explicitly-destroyed `Self` on the current compiler). The
      `Injectable`-analogue two-phase shape is the recommended body:
      initialize every field by hand, then call `self.populate_fields[R](r)`
      to resolve every `Inject` marker in place.
    - `destroy(deinit self)` explicitly releases the instance. Mojo never
      deinitializes a linear type implicitly, so this method is the only
      sanctioned destruction path, and mjdi invokes it right after the
      single use.

    Dependencies are declared with `Inject[T]` fields exactly as for
    regular services; they must be non-linear (a linear type cannot be
    stored in an `Inject` marker, whose bound excludes it).
    """

    def populate_fields[R: DependencyResolver](mut self, mut r: R) raises:
        """Resolves and writes every `Inject` field of `self` in place.

        The default implementation is the linear analogue of the
        `Injectable` two-phase contract: it walks `Self`'s fields through
        reflection and assigns each `Inject` marker its resolved wrapper.
        The walk happens on the receiver (a `mut` method), so the linear
        value never escapes into a generic callee — the current compiler
        rejects passing an explicitly-destroyed type by `mut` into generic
        code, which is why the equivalent scanner helper
        (`dependency_scanner.populate_inject_fields`, used for movable
        services) cannot be reused here.
        """
        comptime types = reflect[Self].field_types()
        comptime count = reflect[Self].field_count()
        comptime for i in range(count):
            comptime FT = types[i]
            comptime if conforms_to(FT, ResolvableField):
                var wrapper = FT.resolve_field[R](r)
                ref dst = rebind[FT](reflect[Self].field_ref[i](self))
                dst = wrapper^

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        """Constructs `Self` in place, resolving declared dependencies.

        Required — there is no default implementation. The recommended
        body is the two-phase shape mirroring the `Injectable` contract,
        with the linear error-path discipline (an explicitly-destroyed
        value must be consumed on every path out of a raising function):

            def __init__[R: DependencyResolver](out self, mut r: R) raises:
                self.config = Inject[DbPool]()
                self.pool_size = 8
                try:
                    self.populate_fields[R](r)
                except e:
                    self^.destroy()
                    raise e

        Initialize every field before the first raising call so `destroy`
        always sees fully initialized storage. Construction happens
        entirely in the caller's storage, so the value is never moved or
        copied. (Delegating to the no-argument constructor with
        `self.__init__()` is not available on the current compiler: the
        call constructs an abandoned temporary instead of initializing
        `self` for an explicitly-destroyed type.)
        """
        ...

    def destroy(deinit self):
        """Releases the instance. Required — Mojo never destroys a linear
        type implicitly."""
        ...


# ===----------------------------------------------------------------------=== #
# The provider descriptor
# ===----------------------------------------------------------------------=== #


struct LinearProvider[T: LinearService](ProviderSpec):
    """Provides the linear service `T` by constructing it in place per use.

    Linear providers have no runtime slot: there is nothing to cache — the
    instance is constructed inside `Container.resolve[T](visitor)`, lent to
    the visitor, and destroyed before the call returns. The descriptor
    participates in the compile-time registry like every other provider: duplicate detection,
    graph validation over `T`'s own `Inject` dependencies, and
    introspection (`provides`, `kind_of`, `scope_of` — with the regular
    movable-bound queries reporting `False` for the linear type, and
    `provides_any` answering for it).
    """

    @staticmethod
    def provides[U: Movable & Deinitable]() -> Bool:
        """Regular (movable-bound) query: never true for a linear service."""
        return U == Self.T

    @staticmethod
    def provides_any[U: AnyType]() -> Bool:
        """Relaxed query: true for the linear service this descriptor provides."""
        return U == Self.T

    @staticmethod
    def kind() -> provider_kind:
        """Linear services are constructed through their declared contract,
        like class providers."""
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def scope_of() -> provider_scope:
        """The linear lifetime: constructed fresh for every use."""
        return materialize[provider_scope.transient]()

    @staticmethod
    def resolve_scope[chain: ProviderQueryable]() -> provider_scope:
        """The linear lifetime is its own; nothing to resolve through a chain."""
        return materialize[provider_scope.transient]()

    @staticmethod
    def validate_with[chain: ProviderQueryable, rest: ProviderQueryable, V: ProviderValidator]() -> None:
        """Validates the linear service's annotation and `Inject` dependencies.

        The `mjdi_linear` annotation check runs here as well as at
        registration: a compile-time registry chain
        (`comptime reg = Registry().register[T]()`) resolves on the
        current compiler without executing method bodies, so the
        registration-time guard alone would be unreachable for the
        common comptime-chain pattern; `Container` construction always
        monomorphizes validation, which makes the diagnostic fire
        reliably.
        """
        reject_unannotated_linear[Self.T]()
        return V.validate_class[Self.T, materialize[provider_scope.transient](), chain]()

    @staticmethod
    def check_unique_against[chain: ProviderQueryable]() -> None:
        """Rejects a duplicate registration for the linear service."""
        comptime assert not chain_provides_any[chain, Self.T](), duplicate_provider_message[Self.T]()

    @staticmethod
    def supply_as[U: Movable & Deinitable, chain: ProviderQueryable, C: ProviderContext](mut c: C) raises -> U:
        """Unreachable: linear services are never supplied by value.

        The movable-bound resolution path cannot even be invoked for a
        linear type; this guard exists so an accidental dispatch produces
        an mjdi diagnostic instead of silent behavior.
        """
        comptime assert False, linear_supply_unreachable_message[Self.T]()

    # --- graph-introspection surface ---

    @staticmethod
    def service_name() -> String:
        """The readable name of the linear service (graph metadata)."""
        return type_name[Self.T]()

    @staticmethod
    def registration() -> provider_origin:
        """Linear providers are registered through the linear overload."""
        return materialize[provider_origin.register_linear]()

    @staticmethod
    def service_is_copyable() -> Bool:
        """Linear services opt out of Copyable by contract."""
        return conforms_to(Self.T, Copyable)

    @staticmethod
    def service_is_linear() -> Bool:
        """Always true for a linear provider's service."""
        return is_linear[Self.T]()

    @staticmethod
    def alias_target_name() -> String:
        """Linear providers are never aliases."""
        return String("")

    @staticmethod
    def render_node[chain: ProviderQueryable, G: GraphRenderer, fmt: graph_render]() -> String:
        return G.render_node[
            Self.T,
            materialize[provider_kind.class_provider](),
            materialize[provider_scope.transient](),
            materialize[provider_origin.register_linear](),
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
            materialize[provider_scope.transient](),
            EmptyChain,
            chain,
            fmt,
        ]()


# ===----------------------------------------------------------------------=== #
# Registration guard
# ===----------------------------------------------------------------------=== #


@inline(.always)
def reject_unannotated_linear[T: LinearService]() -> None:
    """Comptime guard: the linear overload of `register` requires the
    `mjdi_linear` annotation, not just trait conformance."""
    comptime assert is_linear[T](), linear_missing_annotation_message[T]()
