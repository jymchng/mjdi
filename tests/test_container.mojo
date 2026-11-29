# Tests for the runtime container: resolution, providers, runtime errors.
from std.testing import assert_equal, assert_raises

from mjdi import Container, Injectable, Inject, Registry


struct SqlUserRepository(Injectable):
    def find_by_id(self, user_id: Int) -> String:
        return String("sql-user-") + String(user_id)

struct UserRepository(Injectable):
    def find_by_id(self, user_id: Int) -> String:
        return String("user-") + String(user_id)

struct UserService(Injectable):
    var repository: Inject[UserRepository]

    def get_user(self, user_id: Int) -> String:
        return self.repository.value().find_by_id(user_id)

struct AuditTrail(Injectable):
    var repository: Inject[UserRepository]
    var service: Inject[UserService]

    def summary(self) -> String:
        return self.service.value().get_user(7) + "/" + self.repository.value().find_by_id(7)

# Value-provider target types.
struct Config(Copyable):
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url

    def url_value(self) -> String:
        return self.url

struct DbBackedService(Injectable):
    var config: Inject[Config]

    def url(self) -> String:
        return self.config.value().url_value()

# Factory target.
struct FactoryProduct(Injectable):
    var origin: String

    def __init__(out self):
        self.origin = "unfactory"

    @staticmethod
    def build() raises -> FactoryProduct:
        var product = FactoryProduct()
        product.origin = "factory"
        return product^

    def origin_value(self) -> String:
        return self.origin

def failing_product() raises -> FactoryProduct:
    raise Error("factory exploded")


def main() raises:
    # --- simple + nested resolution ---
    comptime reg = (
        Registry()
        .register[UserRepository]()
        .register[UserService]()
        .register[AuditTrail]()
    )
    var app = Container[type_of(reg)]()
    var service = app.resolve[UserService]()
    assert_equal(service.get_user(42), "user-42", "resolved service calls dependency")

    var audit = app.resolve[AuditTrail]()
    assert_equal(audit.summary(), "user-7/user-7", "diamond-free nested graph resolves")

    # --- value providers ---
    comptime vreg = Registry().register_value[Config]().register[DbBackedService]()
    var vapp = Container[type_of(vreg)]()

    with assert_raises(contains="value has been provided"):
        var _ = vapp.resolve[DbBackedService]()
    print("  (missing value correctly rejected)")

    assert_equal(vapp.has_value[Config](), False, "value slot empty before set_value")
    vapp.set_value[Config](Config("db://prod"))
    assert_equal(vapp.has_value[Config](), True, "value slot filled after set_value")
    var backed = vapp.resolve[DbBackedService]()
    assert_equal(backed.url(), "db://prod", "value provider supplies runtime value")

    # Re-resolving a transient class provider sees updated values.
    vapp.set_value[Config](Config("db://staging"))
    var backed2 = vapp.resolve[DbBackedService]()
    assert_equal(backed2.url(), "db://staging", "transient construction sees new value")

    # set_value on a type that is not a value provider is a compile error
    # (covered in compile-fail tests).

    # --- factory providers ---
    comptime freg = Registry().register_factory[FactoryProduct, FactoryProduct.build]()
    var fapp = Container[type_of(freg)]()
    var product = fapp.resolve[FactoryProduct]()
    assert_equal(product.origin_value(), "factory", "factory provider invoked at runtime")

    comptime freg2 = Registry().register_factory[FactoryProduct, failing_product]()
    var fapp2 = Container[type_of(freg2)]()
    with assert_raises(contains="factory exploded"):
        var _ = fapp2.resolve[FactoryProduct]()
    print("  (factory failure propagated)")

    # --- alias providers (type-safe lifetime binding) ---
    comptime areg = (
        Registry()
        .register[SqlUserRepository]()
        .register[UserRepository]()
        .register[UserService]()
        .register_alias[UserRepository, SqlUserRepository]()
    )
    var aapp = Container[type_of(areg)]()
    var aliased = aapp.resolve[UserService]()
    assert_equal(aliased.get_user(5), "user-5", "aliased resolution constructs the requested type")

    print("PASS test_container")
