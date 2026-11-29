# Per-example tests for examples/singleton_lifecycle: golden demo output,
# one-construction-per-container semantics, and copy-out behavior.
from std.testing import assert_equal

from examples.singleton_lifecycle.app import AppConfig, AuditLog, BillingService, run_demo

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    comptime reg = (
        Registry()
        .register_value[AppConfig]()
        .register[AuditLog, provider_scope.singleton]()
        .register[BillingService]()
    )
    var app = Container[type_of(reg)]()
    app.set_value[AppConfig](AppConfig("v1"))

    # The first resolution constructs the container's only AuditLog.
    var direct = app.resolve[AuditLog]()
    assert_equal(direct.stamp(), "v1", "singleton constructed with first config")

    # Later resolutions — direct or nested — receive copies of the
    # canonical instance and keep the construction-time snapshot.
    app.set_value[AppConfig](AppConfig("v2"))
    var rebuilt = app.resolve[AuditLog]()
    assert_equal(rebuilt.stamp(), "v1", "singleton does not rebuild after config change")
    assert_equal(app.resolve[BillingService]().charge(100), "v1:charge-100", "transient consumer sees the singleton snapshot")

    # The singleton's copy constructor hands out independent copies.
    var copy = app.resolve[AuditLog]()
    assert_equal(copy.stamp(), "v1", "copies share the canonical construction")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "v1:charge-100 | v1:charge-250",
        "run_demo golden output",
    )

    print("PASS test_example_singleton_lifecycle")
