# Compile-fail: registering the same linear service twice is rejected
# (through the linear overload of register).
# Expected diagnostic: "duplicate provider registration"
from mjdi import Container, DependencyResolver, LinearService, Registry, mjdi_linear


@__annotation(mjdi_linear)
struct Leased(
    Deinitable where (False, "Leased must be destroyed explicitly with destroy()"),
    Movable where False,
    LinearService,
):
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
    comptime reg = (
        Registry()
        .register[Leased]()
        .register[Leased]()
    )
    var app = Container[type_of(reg)]()
