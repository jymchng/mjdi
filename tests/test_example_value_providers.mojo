# Per-example tests for examples/value_providers: golden demo output plus
# has_value sequencing, transient re-reads, scope mirroring, and the
# missing-value runtime error.
from std.testing import assert_equal, assert_raises

from examples.value_providers.app import AppConfig, DatabasePool, FeatureGate, run_demo

from mjdi import Container, Registry


def main() raises:
    # AppConfig is a plain copyable value the application constructs.
    var config = AppConfig("db://test", 2)
    assert_equal(config.connection_url, "db://test", "config stores url")
    assert_equal(config.retries, 2, "config stores retries")

    comptime reg = (
        Registry()
        .register_value[AppConfig]()
        .register[DatabasePool]()
        .register[FeatureGate]()
    )
    var app = Container[type_of(reg)]()

    # Resolving before set_value raises the missing-value diagnostic.
    assert_equal(app.has_value[AppConfig](), False, "no value before set_value")
    with assert_raises(contains="no value has been provided"):
        var _ = app.resolve[DatabasePool]()
    print("  (missing value rejected)")

    # set_value makes consumers resolvable; consumers see copies.
    app.set_value[AppConfig](AppConfig("db://stage", 1))
    assert_equal(app.has_value[AppConfig](), True, "value present after set_value")
    assert_equal(app.resolve[DatabasePool]().connection_report(), "db://stage (retries=1)", "pool reads config")
    assert_equal(app.resolve[FeatureGate]().status(), "off", "gate off at retries=1")

    # Transient consumers rebuild: a re-set config is visible on the next
    # resolution.
    app.set_value[AppConfig](AppConfig("db://prod", 3))
    assert_equal(app.resolve[DatabasePool]().connection_report(), "db://prod (retries=3)", "pool sees updated config")
    assert_equal(app.resolve[FeatureGate]().is_premium_enabled(), True, "gate enabled at retries=3")
    assert_equal(app.resolve[FeatureGate]().status(), "on", "gate on at retries=3")

    # Scopes copy the configured value at create_scope() time.
    var scope = app.create_scope()
    assert_equal(scope.resolve[FeatureGate]().status(), "on", "scope mirrors container values")
    scope.close_scope()

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "db://prod (retries=3) | premium=on", "run_demo golden output")

    print("PASS test_example_value_providers")
