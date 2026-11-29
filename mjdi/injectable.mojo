# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# `Injectable` — the construction contract for automatically-wired types.
#
# Conforming to `Injectable` (which requires `Defaultable`) opts a struct into
# mjdi's default construction path: default-construct the instance, resolve
# every `Inject` field through the active resolver, run the optional
# `InjectableLifecycle.post_construct` hook, then return the wired instance.
# Types that cannot be default-constructed can still participate in the graph
# as value or factory providers, or provide custom construction by overriding
# `create`.
#

from .dependency_scanner import inject_field_count, populate_inject_fields
from .lifecycle import InjectableLifecycle
from .provider import DependencyResolver


trait Injectable(Defaultable, Movable, Deinitable):
    """A type whose instances mjdi can construct and wire automatically.

    Requirements for the default construction path:

    - the struct must be default-constructible (`Injectable` extends
      `Defaultable`, so give every field a default-initializing
      constructor; `Inject` fields are default-constructed unresolved),
    - dependencies are declared with `Inject[T]` fields.

    Types that need custom construction override `create` (or are provided
    by value/factory providers instead).
    """

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        """Constructs `Self` and resolves its declared dependencies.

        The default implementation default-constructs the instance,
        populates every `Inject` field through reflection, and — when the
        struct also conforms to `InjectableLifecycle` — invokes
        `post_construct()` on the fully wired instance before returning it.
        Override it when automatic construction is unsuitable; an override
        owns the whole construction path, including any lifecycle hooks it
        wants to honor.
        """
        var instance = Self()
        populate_inject_fields[Self, R](instance, r)
        comptime if conforms_to(Self, InjectableLifecycle):
            instance.post_construct()
        return instance^


def resolve_dependencies[T: Injectable, R: DependencyResolver](mut r: R) raises -> T:
    """Resolves `T` through its Injectable construction contract.

    This is the public entry point the default `Injectable.create` uses;
    it is exported so custom construction logic can reuse the same
    resolution machinery.
    """
    return T.create(r)


