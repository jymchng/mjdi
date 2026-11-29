# Compile-fail: the visitor overload of resolve requires a registered
# linear provider.
# Expected diagnostic: "no provider is registered for the linear service"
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


def visit(l: Leased) raises:
    pass


def main() raises:
    comptime reg = Registry()
    var app = Container[type_of(reg)]()
    app.resolve[Leased](visit)
