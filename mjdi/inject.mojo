# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# `Inject[T]` — the explicit dependency marker — and the field-machinery
# contract that lets mjdi populate it through reflection.
#
# A struct field declared as `var repository: Inject[UserRepository]` marks a
# dependency. mjdi discovers `Inject` fields by reflecting over a service's
# field types, resolves each dependency through the active resolver context,
# and writes the resolved wrapper back into the field.
#
# The marker conforms to `ResolvableField`, which is the only coupling between
# the scanner and the marker: the scanner never inspects `Inject`'s storage
# layout, and `Inject` never imports scanner internals.
#

from std.builtin.rebind import rebind_var
from std.os import abort
from std.reflection import reflect

from .errors import type_name, unresolved_dependency_message
from .keyed import (
    DefaultKey,
    Keyed,
    chain_keyed_hint,
    is_default_key,
    missing_qualified_message,
)
from .provider import (
    provider_kind,
    ChainLike,
    DependencyResolver,
    ProviderQueryable,
    TypeChain,
    chain_contains,
    chain_provides,
    chain_render,
    chain_scope_of,
    provider_scope,
)


# ===----------------------------------------------------------------------=== #
# Field machinery contract
# ===----------------------------------------------------------------------=== #


trait ResolvableField(Movable, Deinitable):
    """A struct-field wrapper that mjdi can populate automatically.

    `Inject[T]` is the original conforming type; the P2 wrappers —
    `Inject[T, K]` (the keyed/qualified spelling of the same struct),
    `OptionalInject[T, K]`, and `All[T]` — conform too, so the scanner,
    graph validation, and cycle detection treat every wrapper uniformly
    through this static surface. The scanner never inspects a wrapper's
    storage layout, and the wrappers never import scanner internals.
    """

    @staticmethod
    def resolve_field[R: DependencyResolver](mut r: R) raises -> Self:
        """Produces a fully populated wrapper for the field."""
        ...

    @staticmethod
    def dependency_type_name() -> String:
        """The readable name of the wrapped dependency type (diagnostics)."""
        return String("")

    @staticmethod
    def missing_dependency_message[Q: ProviderQueryable]() -> String:
        """The no-provider message for this dependency; an empty `String`
        selects the generic MJDI-E007 message.

        Keyed/qualified wrappers report MJDI-E021 (naming the key) so a
        miss names exactly what was requested; optional and multi wrappers
        keep the generic spelling (they never miss).
        """
        return String("")

    @staticmethod
    def is_provided_in[Q: ProviderQueryable]() -> Bool:
        """True when the registry chain provides the dependency type."""
        return False

    @staticmethod
    def dependency_kind_in[Q: ProviderQueryable]() -> provider_kind:
        """The registered provider kind of the dependency type.

        Graph-introspection companion of `dependency_scope_in`: edges and
        explanations report the provider kind that will serve the
        dependency. Only meaningful when `is_provided_in[Q]` is true.
        """
        return materialize[provider_kind.class_provider]()

    @staticmethod
    def dependency_scope_in[Q: ProviderQueryable]() -> provider_scope:
        """The registered lifetime of the dependency type."""
        return materialize[provider_scope.transient]()

    @staticmethod
    def cycle_path_from[Q: ProviderQueryable, seen: AnyType]() -> String:
        """Returns a non-empty path when continuing from this field closes a
        cycle; an empty `String` otherwise."""
        return String("")


# ===----------------------------------------------------------------------=== #
# Compile-time graph walk helpers
#
# These live next to `ResolvableField` because the recursion into a
# dependency's own fields is dispatched through the field wrapper's static
# surface; keeping them here is what avoids an import cycle with the
# registry, which is itself `ProviderQueryable`.
# ===----------------------------------------------------------------------=== #


def find_cycle_path[T: AnyType, Q: ProviderQueryable, seen: AnyType]() -> String:
    """Walks `T`'s Inject fields looking for a cycle.

    `seen` is a compile-time `TypeChain` of the consumers traversed so far.
    Returns a human-readable path when a dependency revisits a type in
    `seen`, and an empty `String` when the sub-graph is acyclic.
    """
    comptime if chain_contains[seen, T]():
        comptime prefix = chain_render[seen]()
        return String(comptime (prefix + " -> " + type_name[T]()))
    comptime if not reflect[T].is_struct():
        return String("")
    comptime types = reflect[T].field_types()
    comptime count = reflect[T].field_count()
    comptime for i in range(count):
        comptime FT = types[i]
        comptime if conforms_to(FT, ResolvableField):
            comptime sub = FT.cycle_path_from[Q, TypeChain[T, seen]]()
            comptime if sub.byte_length() > 0:
                return String(comptime (sub))
    return String("")


# ===----------------------------------------------------------------------=== #
# Inject[T, K]
# ===----------------------------------------------------------------------=== #


struct Inject[T: Movable & Deinitable, K: AnyType = DefaultKey](ResolvableField, Defaultable):
    """Marks a service field as an injected dependency of type `T`.

    Example:

        struct UserService(Injectable):
            var repository: Inject[UserRepository]
            var logger: Inject[Logger]

    Fields are default-constructed (unresolved) and populated by the
    container during resolution. Application code reads the dependency
    with `value()`:

        self.repository.value().find_by_id(42)

    Reading `value()` on a wrapper that was never resolved aborts with a
    clear diagnostic instead of failing silently.

    P2-01/P2-02 — qualified dependencies: the second parameter selects a
    keyed registration. `Inject[T]` is `Inject[T, DefaultKey]` (the
    unkeyed registration, fully backward compatible), while
    `Inject[Database, PrimaryDatabaseKey]` resolves the (Database,
    PrimaryDatabaseKey) registration. Unkeyed resolution never matches a
    keyed registration, so a set of keyed implementations can never be
    resolved ambiguously.
    """

    var _slot: Optional[Self.T]

    def __init__(out self):
        """Constructs an unresolved marker. The container fills it later."""
        self._slot = Optional[Self.T](None)

    def __init__(out self, var value: Self.T):
        """Constructs a resolved marker holding `value` (used by mjdi)."""
        self._slot = Optional[Self.T](value^)

    def value(ref self) -> ref[self._slot._value] Self.T:
        """Returns a reference to the resolved dependency.

        Aborts if this marker was never populated by the container, which
        indicates that the service was constructed directly instead of
        being resolved through mjdi.
        """
        if not self._slot.__bool__():
            abort(unresolved_dependency_message[Self.T]())
        return self._slot.value()

    def is_resolved(self) -> Bool:
        """True when the container has populated this marker."""
        return self._slot.__bool__()

    def cloned(self) -> Self where conforms_to(Self.T, Copyable):
        """Returns a copy of this marker with a copy of its dependency.

        Only usable when the dependency type is Copyable; services that
        opt into singleton or scoped lifetimes (which hand out copies of
        the canonical instance) use this in their copy constructor.
        """
        return Inject[Self.T, Self.K](self.value().copy())

    @staticmethod
    def resolve_field[R: DependencyResolver](mut r: R) raises -> Self:
        """Resolves the dependency and returns the populated wrapper.

        The keyed branch resolves `Keyed[T, K]` through the same resolver
        contract and unwraps the instance, so application code reads a
        plain `T` from `value()` exactly like the unkeyed spelling.
        """
        return inject_resolve_field[Self.T, Self.K, R](r)

    @staticmethod
    def dependency_type_name() -> String:
        """The readable dependency type name for diagnostics (the keyed
        spelling names the qualifier)."""
        return inject_dependency_type_name[Self.T, Self.K]()

    @staticmethod
    def missing_dependency_message[Q: ProviderQueryable]() -> String:
        """MJDI-E021 for a missing qualified dependency; the unkeyed
        spelling keeps the generic MJDI-E007 message (with the keyed hint
        when keyed registrations of the same abstraction exist)."""
        return inject_missing_dependency_message[Self.T, Self.K, Q]()

    @staticmethod
    def is_provided_in[Q: ProviderQueryable]() -> Bool:
        """True when the registry chain provides the (service, key) pair."""
        return inject_is_provided_in[Self.T, Self.K, Q]()

    @staticmethod
    def dependency_scope_in[Q: ProviderQueryable]() -> provider_scope:
        """The registered lifetime of the (service, key) pair."""
        return inject_dependency_scope_in[Self.T, Self.K, Q]()

    @staticmethod
    def dependency_kind_in[Q: ProviderQueryable]() -> provider_kind:
        """The registered provider kind of the (service, key) pair."""
        return inject_dependency_kind_in[Self.T, Self.K, Q]()

    @staticmethod
    def cycle_path_from[Q: ProviderQueryable, seen: AnyType]() -> String:
        """Continues the cycle walk into `Self.T`'s own dependencies (the
        qualifier does not change the walk: a keyed dependency's service
        has the same Inject fields as the unkeyed one)."""
        return find_cycle_path[Self.T, Q, seen]()


# ===----------------------------------------------------------------------=== #
# Keyed dispatch helpers (explicit comptime parameters; Self-referencing
# comptime conditions can mis-evaluate on the target compiler, so every
# keyed branch routes through a free function the same way the rest of
# the chain machinery does)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def inject_resolve_field[T: Movable & Deinitable, K: AnyType, R: DependencyResolver](
    mut r: R
) raises -> Inject[T, K]:
    """Resolves the (service, key) pair: the unkeyed spelling through the
    plain resolver contract, the qualified spelling through its
    `Keyed[T, K]` registration, unwrapping the instance on the way back."""
    comptime if is_default_key[K]():
        return Inject[T, K](r.resolve[T]())
    var wrapped = r.resolve[Keyed[T, K]]()
    return Inject[T, K](wrapped.unwrap())


@inline(.always)
def inject_dependency_type_name[T: AnyType, K: AnyType]() -> String:
    comptime if is_default_key[K]():
        return type_name[T]()
    comptime msg = (
        type_name[T]() + " (key: " + type_name[K]() + ")"
    )
    return msg


@inline(.always)
def inject_missing_dependency_message[T: AnyType, K: AnyType, Q: ProviderQueryable]() -> String:
    """The qualified-dependency missing-provider dispatcher (P2-01/P2-02).

    The default-key branch reports the generic MJDI-E007 message with the
    keyed-registrations hint appended; a qualified key reports MJDI-E021
    (naming the requested (service, key) pair). Same conditions as the
    delegated builders; this builder only selects the spelling."""
    comptime if is_default_key[K]():
        comptime hint = chain_keyed_hint[Q, T]()
        return keyed_registrations_hint_message[T, hint]()
    else:
        return missing_qualified_message[T, K]()


@inline(.always)
def keyed_registrations_hint_message[T: AnyType, hint: String]() -> String:
    """The complete MJDI-E007 message for a missing unkeyed dependency
    `T`, with the keyed-registrations hint appended when such
    registrations exist (the single-level branch keeps the comptime
    evaluation reliable in the deep validation-walk context)."""
    comptime head = (
        "mjdi: no provider is registered for dependency '"
        + type_name[T]()
        + "' required by this service.' Register it with "
        "Registry().register[...] (or a value/factory/"
        "alias provider) before creating a Container."
    )
    comptime if hint.byte_length() > 0:
        comptime with_hint = (
            head
            + " Note: keyed registrations exist for '"
            + type_name[T]()
            + "': "
            + hint
            + "; qualify the dependency (Inject[T, K]) to select one."
            + " [diagnostic MJDI-E007]"
        )
        return String(comptime (with_hint))
    else:
        comptime without_hint = head + " [diagnostic MJDI-E007]"
        return String(comptime (without_hint))


@inline(.always)
def inject_is_provided_in[T: Movable & Deinitable, K: AnyType, Q: ProviderQueryable]() -> Bool:
    comptime if is_default_key[K]():
        return chain_provides[Q, T]()
    return chain_provides[Q, Keyed[T, K]]()


@inline(.always)
def inject_dependency_scope_in[T: Movable & Deinitable, K: AnyType, Q: ProviderQueryable]() -> provider_scope:
    comptime if is_default_key[K]():
        return chain_scope_of[Q, T]()
    return chain_scope_of[Q, Keyed[T, K]]()


@inline(.always)
def inject_dependency_kind_in[T: Movable & Deinitable, K: AnyType, Q: ProviderQueryable]() -> provider_kind:
    comptime if is_default_key[K]():
        return Q.kind_of[T]()
    return Q.kind_of[Keyed[T, K]]()
