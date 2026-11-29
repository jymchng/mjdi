# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Optional dependencies (P2-04).
#
# `OptionalInject[T]` marks a dependency that MAY be absent from the
# registry. Resolution returns `None` when no provider is registered —
# decided at COMPILE TIME for the container's own registry (no runtime
# probing), so an absent optional compiles to a `None` store while a
# PRESENT optional still constructs through its ordinary provider.
#
#     struct Telemetry(Injectable): ...
#
#     struct UserService(Injectable):
#         var telemetry: OptionalInject[Telemetry]
#
#     def report(self) -> String:
#         if self.telemetry.present():
#             return self.telemetry.value().collect()
#         return "telemetry off"
#
# The three hard rules (test-pinned):
#
# 1. A missing OPTIONAL provider yields `None` — explicitly, at compile
#    time for the container's registry.
# 2. A missing REQUIRED provider still fails — `Inject[T]` behavior is
#    unchanged; `OptionalInject` never weakens it.
# 3. A PRESENT provider that FAILS during construction propagates the
#    error unchanged — optional never hides construction failures; only
#    absence is optional, never failure.
#
# Qualified form: `OptionalInject[T, K]` resolves the (T, K) keyed
# registration when it exists (P2-01 integration).
#

from std.os import abort

from .errors import type_name, unresolved_dependency_message
from .inject import ResolvableField, find_cycle_path
from .keyed import DefaultKey, Keyed, chain_keyed_hint, is_default_key
from .provider import (
    DependencyResolver,
    ProviderQueryable,
    materialize,
    provider_kind,
    provider_scope,
)


struct OptionalInject[T: Movable & Deinitable, K: AnyType = DefaultKey](
    ResolvableField, Defaultable
):
    """Marks a service field as an optional dependency of type `T`.

    `present()` reports whether the dependency resolved to an instance;
    `value()` returns the instance and aborts with MJDI-A001 (the same
    unresolved-marker discipline as `Inject`) when absent — absence is
    observable through `present()`, never through a silent default
    instance.
    """

    var _slot: Optional[Self.T]

    def __init__(out self):
        """Constructs an unresolved marker (absent until populated)."""
        self._slot = Optional[Self.T](None)

    def __init__(out self, var value: Self.T):
        """Constructs a resolved marker holding `value` (used by mjdi)."""
        self._slot = Optional[Self.T](value^)

    def __init__(out self, var value: Optional[Self.T]):
        """Constructs a marker from an already-resolved optional (used by
        mjdi's resolution path — `None` stays absent)."""
        self._slot = value^

    def present(self) -> Bool:
        """True when the dependency is present (a provider was
        registered AND resolved successfully)."""
        return self._slot.__bool__()

    def value(ref self) -> ref[self._slot._value] Self.T:
        """Returns a reference to the resolved dependency.

        Aborts if the dependency is absent: `value()` is only valid
        behind a `present()` check (MJDI-A001, the same discipline as
        `Inject.value()`).
        """
        if not self._slot.__bool__():
            abort(unresolved_dependency_message[Self.T]())
        return self._slot.value()

    @staticmethod
    def resolve_field[R: DependencyResolver](mut r: R) raises -> Self:
        """Resolves the optional dependency: `None` when the registry
        has no provider for it, the resolved instance otherwise."""
        return optional_resolve_field[Self.T, Self.K, R](r)

    @staticmethod
    def dependency_type_name() -> String:
        comptime msg = ("'" + type_name[Self.T]() + "' (optional)")
        return msg

    @staticmethod
    def missing_dependency_message[Q: ProviderQueryable]() -> String:
        # Optionals never fail the missing-provider validation — that is
        # the feature. Absence is a runtime `present() == False`. The
        # generic MJDI-E007 message is therefore unreachable through the
        # Optional wrapper by design.
        return String("")

    @staticmethod
    def is_provided_in[Q: ProviderQueryable]() -> Bool:
        # An optional dependency never fails validation; presence is
        # decided per-resolution instead (documented rule 1).
        return True

    @staticmethod
    def dependency_kind_in[Q: ProviderQueryable]() -> provider_kind:
        return Q.kind_of[Self.T]()

    @staticmethod
    def dependency_scope_in[Q: ProviderQueryable]() -> provider_scope:
        return Q.scope_of[Self.T]()

    @staticmethod
    def cycle_path_from[Q: ProviderQueryable, seen: AnyType]() -> String:
        """Continues the cycle walk into the element type's dependencies
        — a present optional constructs through its provider, so cycles
        through optional dependencies are detected exactly like ordinary
        ones."""
        return find_cycle_path[Self.T, Q, seen]()


@inline(.always)
def optional_resolve_field[
    T: Movable & Deinitable, K: AnyType, R: DependencyResolver
](mut r: R) raises -> OptionalInject[T, K]:
    """The optional resolution: unkeyed through `resolve_optional[T]`,
    qualified through `resolve_optional[Keyed[T, K]]` (unwrapping the
    wrapper when present). Construction failures propagate unchanged —
    only absence becomes `None`."""
    comptime if is_default_key[K]():
        return OptionalInject[T, K](r.resolve_optional[T]())
    var wrapped = r.resolve_optional[Keyed[T, K]]()
    if wrapped is None:
        return OptionalInject[T, K](Optional[T](None))
    var w = wrapped.take()
    return OptionalInject[T, K](Optional[T](w.unwrap()))
