# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Reflection-based dependency discovery and field population.
#
# The scanner is the only mjdi module that talks to `std.reflection` directly
# (besides diagnostics): it enumerates a service's fields, recognizes
# `ResolvableField` markers, resolves each dependency through the active
# resolver context, and writes the populated marker back into the field.
#
# All field walks happen at compile time (`comptime for` over reflected field
# types); the runtime work is just the resolve calls and the field writes.
#

from std.builtin.rebind import rebind
from std.reflection import reflect

from .inject import ResolvableField
from .provider import DependencyResolver


def populate_inject_fields[T: AnyType, R: DependencyResolver](
    mut instance: T, mut r: R
) raises:
    """Resolves and writes every `Inject` field of `instance`.

    `instance` must be fully default-constructed; only marker fields are
    touched, so plain fields keep the values their constructor set.
    """
    comptime types = reflect[T].field_types()
    comptime count = reflect[T].field_count()
    comptime for i in range(count):
        comptime FT = types[i]
        comptime if conforms_to(FT, ResolvableField):
            populate_field[T, FT, R, i](instance, r)


@inline(.always)
def populate_field[
    T: AnyType, FT: ResolvableField, R: DependencyResolver, field_index: Int
](mut instance: T, mut r: R) raises:
    """Populates the marker field at `field_index` of `instance`."""
    var wrapper = FT.resolve_field[R](r)
    ref dst = rebind[FT](reflect[T].field_ref[field_index](instance))
    dst = wrapper^


def inject_field_count[T: AnyType]() -> Int:
    """Returns the number of Inject-marker fields of `T` (introspection)."""
    return _count_markers[T, 0, reflect[T].field_count()]()


def _count_markers[T: AnyType, start: Int, total: Int]() -> Int:
    """Comptime recursion counting ResolvableField fields from `start`."""
    comptime if start == total:
        return 0
    comptime FT = reflect[T].field_at[start].T
    comptime if conforms_to(FT, ResolvableField):
        return 1 + _count_markers[T, start + 1, total]()
    return _count_markers[T, start + 1, total]()


def has_inject_fields[T: AnyType]() -> Bool:
    """True when `T` declares at least one Inject-marker field."""
    return inject_field_count[T]() > 0
