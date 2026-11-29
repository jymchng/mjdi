# Compile-fail: the visitor overload of resolve requires the mjdi_linear
# annotation even when T conforms to LinearService.
# Expected diagnostic: "to carry the 'mjdi:linear' annotation"
from mjdi import Container, DependencyResolver, LinearService, Registry


struct Leased(LinearService):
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


def visit(l: Leased) raises:
    pass


def main() raises:
    comptime reg = Registry()
    var app = Container[type_of(reg)]()
    app.resolve[Leased](visit)
