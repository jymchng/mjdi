# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Multi-bindings / collections (P2-03).
#
# `All[T]` is a field wrapper that resolves EVERY implementation of the
# abstraction `T` the registry declares — unkeyed providers of `T` and
# keyed registrations whose base service is `T` — into a statically
# known, registration-ordered collection:
#
#     struct EventHandler(Injectable): ...
#     struct AuditHandler(EventHandler, Injectable): ...
#     struct MetricsHandler(EventHandler, Injectable): ...
#
#     struct Dispatcher(Injectable):
#         var handlers: All[EventHandler]
#
#     comptime reg = (
#         Registry()
#         .register[AuditHandler]()
#         .register[MetricsHandler]()
#         .register[Dispatcher]()
#     )
#
# Membership is statically known: the registry chain is a compile-time
# type, and `provide_all_into` walks it with `comptime` dispatch — there
# is no runtime reflection and no dynamic discovery. Ordering is
# deterministic (registration order, oldest first — the same order
# `graph_nodes` renders). Each element's own provider lifetime applies:
# transient elements are constructed fresh for the collection; singleton
# and scoped elements are copies of their canonical instances.
#
# Ownership: the collection owns its elements (a `List[T]` of instances);
# canonical instances stay owned by their caching context. Teardown:
# dropping the list destroys the elements through ordinary Mojo
# deinitialization (mjdi never cached them).
#

from std.collections import List

from .errors import type_name


@inline(.always)
def multi_element_not_copyable_message[T: AnyType]() -> String:
    """The multi-binding element-not-copyable diagnostic.

    Stable diagnostic ID: MJDI-E028 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: the multi-binding collection of '"
        + type_name[T]()
        + "' requires the element type to conform to Copyable (the "
        "collection is a List the consumer iterates and copies). Declare "
        "the struct Copyable, or consume implementations individually "
        "with Inject[T] / Inject[T, K]. [diagnostic MJDI-E028]"
    )
    return msg
from .inject import ResolvableField, find_cycle_path
from .provider import (
    DependencyResolver,
    ProviderQueryable,
    materialize,
    provider_kind,
    provider_scope,
)


struct All[T: Movable & Deinitable](ResolvableField, Defaultable):
    """Marks a service field as a collection of every implementation of
    `T` (`All[EventHandler]` above).

    `value()` returns the resolved `List[T]`. An abstraction with no
    registered providers yields an EMPTY collection — a deliberate,
    documented semantic (plugin-style sets are legitimately empty), so
    `All[T]` never fails validation and never hides a typo: the registry
    type is the membership list, inspectable with `graph_json` and the
    `count_in[T]` container query.
    """

    var _items: List[Self.T]

    def __init__(out self):
        """Constructs an unresolved marker (empty collection)."""
        self._items = List[Self.T]()

    def __init__(out self, var items: List[Self.T]):
        """Constructs a resolved marker holding `items` (used by mjdi)."""
        self._items = items^

    def value(ref self) -> ref[self._items] List[Self.T]:
        """Returns a reference to the resolved collection.

        The collection is a `List` of owned instances held by this
        marker; readers iterate it directly (mutating the list itself
        is local to the reference — the underlying buffer is shared
        with the marker per `List` semantics).
        """
        return self._items

    def is_resolved(self) -> Bool:
        """True when the container has populated this marker."""
        return len(self._items) > 0

    def size(self) -> Int:
        """The number of elements in the resolved collection."""
        return len(self._items)

    @staticmethod
    def resolve_field[R: DependencyResolver](mut r: R) raises -> Self:
        """Resolves every implementation of `T` through the resolver's
        multi-binding contract (`resolve_all`, registration order)."""
        comptime assert conforms_to(Self.T, Copyable), multi_element_not_copyable_message[Self.T]()
        return All[Self.T](r.resolve_all[Self.T]())

    @staticmethod
    def dependency_type_name() -> String:
        comptime msg = ("all implementations of '" + type_name[Self.T]() + "'")
        return msg

    @staticmethod
    def missing_dependency_message[Q: ProviderQueryable]() -> String:
        # Collections are never "missing": an empty collection is valid
        # (the generic MJDI-E007 path is unreachable for All).
        return String("")

    @staticmethod
    def is_provided_in[Q: ProviderQueryable]() -> Bool:
        # Collections never fail the missing-provider validation: an
        # empty collection is a documented, legitimate state.
        return True

    @staticmethod
    def dependency_kind_in[Q: ProviderQueryable]() -> provider_kind:
        """The provider kind of the FIRST element (graph introspection;
        mixed-kind collections label with the first registration)."""
        return Q.kind_of[Self.T]()

    @staticmethod
    def dependency_scope_in[Q: ProviderQueryable]() -> provider_scope:
        """The lifetime of the FIRST element (graph introspection;
        collections may mix lifetimes — see docs/multi-bindings.md)."""
        return Q.scope_of[Self.T]()

    @staticmethod
    def cycle_path_from[Q: ProviderQueryable, seen: AnyType]() -> String:
        """Continues the cycle walk into the element type's own
        dependencies — elements are constructed for the collection, so
        their dependency graphs participate in cycle detection."""
        return find_cycle_path[Self.T, Q, seen]()
