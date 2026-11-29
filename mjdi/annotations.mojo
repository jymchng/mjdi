# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Compile-time annotations for linear services.
#
# Mojo lets a struct opt out of the `Movable` and `Deinitable` traits
# (`Movable where False`, `Deinitable where False`), which turns it into a
# *linear type*: a value that cannot be copied, cannot be moved, and must be
# destroyed through an explicit method call instead of being deinitialized
# automatically. See the "Linear types" section of the ownership-and-lifecycle
# documentation for the language-level contract.
#
# mjdi recognizes linear services through a struct annotation. The compiler's
# `@__annotation(...)` decorator attaches compile-time annotation values to a
# struct; mjdi reads them back through `std.reflection`:
#
#     from mjdi import LinearService, is_linear, mjdi_linear
#
#     @__annotation(mjdi_linear)
#     struct DbLease(LinearService):
#         var pool: Inject[DbPool]
#
#         def __init__(out self):
#             self.pool = Inject[DbPool]()
#
#         def destroy(deinit self):
#             print("releasing lease")
#
# `mjdi_linear` is the canonical annotation value — a comptime variable whose
# payload is the literal string `"mjdi:linear"`. The query `is_linear[T]()`
# reports whether `T` carries it; the registry and the container use that
# query to enforce the linear rules described in `docs/linear-services.md`.
#
# Why the marker is a value of type `LinearMarker` rather than a bare string:
# on the current compiler, reflection can attach string annotations but the
# annotation element read back through `reflect[T].annotations()` is a
# compile-time-dependent value that supports no equality or conversion
# operations while `T` is generic (the frontend rejects `__eq__`, `__str__`,
# and `StaticString` conversion). What the frontend *does* prove on dependent
# values is `conforms_to(type_of(ann), Trait)`, so mjdi encodes the marker as
# a struct value (carrying the canonical literal) and recognizes it by its
# type — the same provable-intrinsic pattern the dependency scanner uses for
# reflected field types. `LinearMarker.label` keeps the literal string
# first-class: tooling and diagnostics print `mjdi_linear.label`, which still
# equals `"mjdi:linear"`.
#
# The reflection surface for annotations is verified by
# `experiments/exp7_annotations.mojo` on the target compiler (see the
# feature-verification matrix in `docs/technical-investigation.md`).

from std.reflection import reflect


# ===----------------------------------------------------------------------=== #
# The canonical linear annotation
# ===----------------------------------------------------------------------=== #


trait LinearAnnotation:
    """The type-level contract of the mjdi linear marker value.

    `is_linear[T]()` recognizes the marker by checking that an annotation
    value's type conforms to this trait — the only comparison the compiler
    proves for compile-time-dependent annotation values. mjdi owns this
    trait; third-party code cannot accidentally satisfy it because the only
    conforming type in a mjdi program is `LinearMarker`.
    """
    pass


struct LinearMarker(LinearAnnotation):
    """The value type of the canonical linear annotation.

    The struct wraps the canonical literal `"mjdi:linear"` so the string
    stays the single source of truth (diagnostics and tooling read
    `mjdi_linear.label`), while the annotation itself remains recognizable
    at compile time through the `LinearAnnotation` trait.
    """

    var label: StaticString

    def __init__(out self):
        self.label = "mjdi:linear"


comptime mjdi_linear = LinearMarker()

# The annotation value that marks a struct as a linear service.
#
# Pass it (or any comptime value of `LinearMarker`) to `@__annotation(...)`
# above the struct definition:
#
#     @__annotation(mjdi_linear)
#     struct DbLease(LinearService):
#         ...


# ===----------------------------------------------------------------------=== #
# The compile-time query
# ===----------------------------------------------------------------------=== #


def _scan_annotations[T: AnyType, index: Int, total: Int]() -> Bool:
    """Compile-time recursion over `T`'s annotation list.

    Each recursive instantiation sees a concrete `index`, which is what
    makes the annotation element's dependent type tractable for the
    `conforms_to`/`type_of` check.
    """
    comptime if index == total:
        return False
    comptime ann = reflect[T].annotations()[index]
    comptime if conforms_to(type_of(ann), LinearAnnotation):
        return True
    return _scan_annotations[T, index + 1, total]()


def is_linear[T: AnyType]() -> Bool:
    """True when `T` carries the `mjdi_linear` annotation.

    The check is purely compile time: the annotation list is read through
    reflection and the marker is recognized by its type (see the module
    comment for why the comparison is type-level rather than value-level),
    so a linear service is recognized everywhere mjdi needs it — at
    registration, in graph introspection, and in
    `Container.resolve[T](visitor)`.
    """
    return _scan_annotations[T, 0, len(reflect[T].annotations())]()
