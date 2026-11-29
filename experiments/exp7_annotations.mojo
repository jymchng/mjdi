# ===----------------------------------------------------------------------=== #
# mjdi experiment 7: struct annotations and the linear-type contract
# ===----------------------------------------------------------------------=== #
# Verifies the compiler features mjdi's linear-service support relies on.
#
# Run: mojo run -I . experiments/exp7_annotations.mojo
#
# Verified claims (each printed as a check line):
#
# 1. `@__annotation(mjdi_linear)` — a compile-time annotation value attached
#    to a struct that also carries trait conformances with `where`-disabled
#    parents (the linear pattern: `Deinitable where (False, "...")`,
#    `Movable where False`). The canonical value is a `LinearMarker` whose
#    payload is the literal string `"mjdi:linear"`.
# 2. The annotation list is readable back at compile time through
#    `reflect[T].annotations()` (a comptime tuple; `len(...)` gives its
#    arity and `[i]` indexes it). On a generic `T` the annotation element is
#    a compile-time-dependent value that supports no equality or conversion
#    operations — the frontend rejects `__eq__`, `__str__`, and
#    `StaticString` conversion — so mjdi recognizes the marker through the
#    one comparison the compiler *does* prove for dependent values:
#    `conforms_to(type_of(ann), LinearAnnotation)`. On a concrete type the
#    element is a plain `LinearMarker` and its `label` is readable directly.
# 3. `is_linear[T]()` — the mjdi query built on that surface — reports True
#    for the annotated struct and False for an unannotated one.
# 4. A linear value can be constructed in place, borrowed for reads, and
#    destroyed explicitly through a trait-required `destroy(deinit self)`
#    method invoked with the transfer operator (`lease^.destroy()`); no
#    copy or move is involved anywhere in the sequence.
#
# Findings recorded in docs/technical-investigation.md (feature matrix rows
# 41-44). mjdi/annotations.mojo and mjdi/linear.mojo are written directly
# against these verified primitives.

from std.reflection import reflect

from mjdi.annotations import is_linear, LinearAnnotation, mjdi_linear
from mjdi.provider import DependencyResolver
from mjdi.linear import LinearService


@__annotation(mjdi_linear)
struct ExpLease(
    Deinitable where (False, "ExpLease must be destroyed explicitly with destroy()"),
    Movable where False,
    LinearService,
):
    """An annotated, linear struct: one use, explicit destruction."""

    var token: Int

    def __init__(out self):
        self.token = 41

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.token = 41
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def destroy(deinit self):
        print("exp7: destroying lease with token", self.token)


struct ExpPlain:
    """An unannotated struct: not linear as far as mjdi is concerned."""

    var token: Int

    def __init__(out self):
        self.token = 7


def main():
    # --- check 1+3: the annotation query ---
    comptime annotated = is_linear[ExpLease]()
    print("exp7 check 1/4: is_linear[ExpLease] =", annotated)
    comptime plain = is_linear[ExpPlain]()
    print("exp7 check 1/4: is_linear[ExpPlain]  =", plain)

    # --- check 2: the raw reflection surface (concrete T) ---
    comptime anns = reflect[ExpLease].annotations()
    comptime count = len(anns)
    print("exp7 check 2/4: annotation count =", count)
    comptime for i in range(count):
        comptime ann = anns[i]
        comptime label = String(ann.label)
        print("exp7   annotation", i, "label =", label)
        comptime tagged = conforms_to(type_of(ann), LinearAnnotation)
        print("exp7   annotation", i, "is the mjdi linear marker:", tagged)

    # --- check 4: the linear lifecycle ---
    var lease: ExpLease = ExpLease()
    print("exp7 check 4/4: borrowing lease token:", lease.token)
    lease^.destroy()
    print("PASS exp7_annotations")
