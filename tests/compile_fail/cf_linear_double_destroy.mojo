# compile-fail: a linear value must be destroyed exactly once — the second
# destroy() of a consumed value is rejected by the compiler (use of
# uninitialized value).
from mjdi import Container, DependencyResolver, LinearService, Registry, mjdi_linear


@__annotation(mjdi_linear)
struct SingleUse(LinearService):
    var tag: String

    def __init__(out self):
        self.tag = "single-use"

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.tag = "single-use"
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def destroy(deinit self):
        print("destroying:", self.tag)


def main() raises:
    comptime reg = Registry().register[SingleUse]()
    var app = Container[type_of(reg)]()
    var manual = SingleUse(app)
    manual^.destroy()
    manual^.destroy()  # the compiler rejects the double destruction
