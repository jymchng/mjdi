# Per-example tests for examples/factory_providers: golden demo output,
# per-resolve freshness, counter persistence within one instance, factory
# failure propagation, and factory products injected into consumers.
from std.testing import assert_equal, assert_raises

from examples.factory_providers.app import (
    Connection,
    QueryService,
    connect_primary,
    failing_connect,
    run_demo,
)

from mjdi import Container, Registry


def main() raises:
    # The factory builds connections; each resolve produces a fresh one.
    comptime reg = (
        Registry()
        .register_factory[Connection, connect_primary]()
        .register[QueryService]()
    )
    var app = Container[type_of(reg)]()

    var first = app.resolve[Connection]()
    assert_equal(first.handle("q1"), "ok:q1:1", "fresh connection starts at zero")
    assert_equal(first.handle("q2"), "ok:q2:2", "state persists within one instance")

    var second = app.resolve[Connection]()
    assert_equal(second.handle("q3"), "ok:q3:1", "a new resolve constructs anew")

    # The factory function itself is a plain callable.
    var direct = connect_primary()
    assert_equal(direct.handle("q4"), "ok:q4:1", "factory callable builds directly")

    # A raising factory propagates its error to the resolver.
    comptime bad_reg = Registry().register_factory[Connection, failing_connect]()
    var bad_app = Container[type_of(bad_reg)]()
    with assert_raises(contains="primary datastore unreachable"):
        var _ = bad_app.resolve[Connection]()
    print("  (factory failure propagated)")

    # Factory products are injected into consumers like any dependency.
    var service = app.resolve[QueryService]()
    assert_equal(service.run("users"), "ok:users:1", "consumer uses its own connection")
    assert_equal(service.run("orders"), "ok:orders:2", "consumer keeps its connection")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "ok:users:1 | ok:orders:2 | ok:cache:1",
        "run_demo golden output",
    )

    print("PASS test_example_factory_providers")
