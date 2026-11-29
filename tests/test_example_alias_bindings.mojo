# Per-example tests for examples/alias_bindings: golden demo output, the
# alias-inherited singleton caching, and the plain-transient contrast.
from std.testing import assert_equal

from examples.alias_bindings.app import AppConfig, SqlUserRepository, UserRepository, run_demo

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    # The alias registry: UserRepository inherits SqlUserRepository's
    # singleton lifetime, so it is constructed exactly once.
    comptime alias_reg = (
        Registry()
        .register_value[AppConfig]()
        .register[SqlUserRepository, provider_scope.singleton]()
        .register_alias[UserRepository, SqlUserRepository]()
    )
    var alias_app = Container[type_of(alias_reg)]()
    alias_app.set_value[AppConfig](AppConfig("r1"))

    # The concrete singleton is resolved first and caches "r1".
    var sql_first = alias_app.resolve[SqlUserRepository]()
    assert_equal(sql_first.revision(), "r1", "singleton caches its construction")

    # First aliased resolution constructs and caches UserRepository.
    var first = alias_app.resolve[UserRepository]()
    assert_equal(first.revision(), "r1", "aliased resolve constructs UserRepository")

    alias_app.set_value[AppConfig](AppConfig("r2"))
    var second = alias_app.resolve[UserRepository]()
    assert_equal(second.revision(), "r1", "alias cached with the target's singleton scope")

    # The concrete singleton keeps its snapshot as well.
    var sql_second = alias_app.resolve[SqlUserRepository]()
    assert_equal(sql_second.revision(), "r1", "singleton copies share one construction")

    # Without the alias, the same type is transient: rebuilt per resolve.
    comptime plain_reg = (
        Registry()
        .register_value[AppConfig]()
        .register[UserRepository]()
    )
    var plain_app = Container[type_of(plain_reg)]()
    plain_app.set_value[AppConfig](AppConfig("r1"))
    var _ = plain_app.resolve[UserRepository]()
    plain_app.set_value[AppConfig](AppConfig("r2"))
    assert_equal(
        plain_app.resolve[UserRepository]().revision(),
        "r2",
        "transient rebuilds with the updated config",
    )

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "r1 | r1 | plain:r2", "run_demo golden output")

    print("PASS test_example_alias_bindings")
