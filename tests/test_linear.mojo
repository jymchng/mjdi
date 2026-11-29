# Tests for linear services: the mjdi_linear annotation, the linear
# overloads of register/resolve, and the construct-lend-destroy lifecycle.
from std.testing import assert_equal

from mjdi import (
    Container,
    DependencyResolver,
    Inject,
    LinearService,
    Registry,
    is_linear,
    mjdi_linear,
)


struct LeaseConfig(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


@__annotation(mjdi_linear)
struct LeaseSession(
    Deinitable where (False, "LeaseSession must be destroyed explicitly with destroy()"),
    Movable where False,
    LinearService,
):
    """A linear service with a declared dependency; uses the default
    in-place construction contract."""
    var config: Inject[LeaseConfig]
    var visits: Int

    def __init__(out self):
        self.config = Inject[LeaseConfig]()
        self.visits = 1

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.config = Inject[LeaseConfig]()
        self.visits = 1
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def destroy(deinit self):
        print("destroyed:", self.config.value().label)


@__annotation(mjdi_linear)
struct PooledLease(
    Deinitable where (False, "PooledLease must be destroyed explicitly with destroy()"),
    Movable where False,
    LinearService,
):
    """A linear service with a custom constructor override."""
    var config: Inject[LeaseConfig]
    var attempts: Int

    def __init__(out self):
        self.config = Inject[LeaseConfig]()
        self.attempts = 0

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.config = Inject[LeaseConfig]()
        self.attempts = 99
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def destroy(deinit self):
        print("destroyed pooled:", self.config.value().label, "attempts:", self.attempts)


def visit_and_print(s: LeaseSession) raises:
    print("visited:", s.config.value().label, "visits:", s.visits)


def visit_and_assert(s: LeaseSession) raises:
    assert_equal(
        s.config.value().label, "lease-two", "linear service is constructed fresh per use"
    )
    assert_equal(s.visits, 1, "linear service state starts at its constructor value")


def visit_pooled(s: PooledLease) raises:
    assert_equal(s.attempts, 99, "custom init_into override ran")
    assert_equal(
        s.config.value().label, "pooled", "custom construction still resolves Inject fields"
    )


def main() raises:
    # --- annotation query ---
    comptime annotated = is_linear[LeaseSession]()
    assert_equal(annotated, True, "annotated struct is recognized as linear")
    comptime plain = is_linear[LeaseConfig]()
    assert_equal(plain, False, "unannotated struct is not linear")

    # --- registration and compile-time introspection ---
    comptime reg = (
        Registry()
        .register_value[LeaseConfig]()
        .register[LeaseSession]()
        .register[PooledLease]()
    )
    comptime provides_session = type_of(reg).provides_any[LeaseSession]()
    assert_equal(provides_session, True, "registry provides the linear service (provides_any)")
    comptime provides_pooled = type_of(reg).provides_any[PooledLease]()
    assert_equal(provides_pooled, True, "registry provides the second linear service")

    # --- the resolve lifecycle: construct, lend, destroy ---
    var app = Container[type_of(reg)]()
    app.set_value[LeaseConfig](LeaseConfig("lease-one"))
    app.resolve[LeaseSession](visit_and_print)

    # A second use constructs a fresh instance: the configuration captured
    # at construction follows the newly supplied value, and the visited
    # state starts over at the constructor's values.
    app.set_value[LeaseConfig](LeaseConfig("lease-two"))
    app.resolve[LeaseSession](visit_and_assert)

    # Custom in-place construction through the init_into override.
    app.set_value[LeaseConfig](LeaseConfig("pooled"))
    app.resolve[PooledLease](visit_pooled)

    print("PASS test_linear")
