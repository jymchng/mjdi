# Compile-fail: the linear overload of register requires the mjdi_linear
# annotation, not just LinearService conformance.
# Expected diagnostic: "does not carry the 'mjdi:linear' annotation"
from mjdi import Container, DependencyResolver, LinearService, Registry, mjdi_linear


struct Leased(
    Deinitable where (False, "Leased must be destroyed explicitly with destroy()"),
    Movable where False,
    LinearService,
):
    """Conforms to LinearService but is NOT annotated as linear."""

    def __init__(out self):
        pass

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def destroy(deinit self):
        pass


def main() raises:
    comptime reg = Registry().register[Leased]()
    var app = Container[type_of(reg)]()
