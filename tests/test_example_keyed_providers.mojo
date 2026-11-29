# Per-example tests for examples/keyed_providers: golden demo output
# plus direct exercises of every struct declared in the example module.
from std.testing import assert_equal

from examples.keyed_providers.app import (
    AnalyticsService,
    Database,
    OrderService,
    PrimaryKey,
    AnalyticsKey,
    make_analytics,
    make_primary,
    run_demo,
)

from mjdi import Container, Inject, Keyed, Registry


def main() raises:
    # Database is constructible directly with a tag.
    var db = Database("direct")
    assert_equal(db.query(), "direct-rows", "direct construction")

    # The factories produce distinct implementations.
    var primary = make_primary()
    assert_equal(primary.query(), "primary-rows", "primary factory")
    var analytics = make_analytics()
    assert_equal(analytics.query(), "analytics-rows", "analytics factory")

    # Keyed resolution picks each registration deterministically.
    comptime reg = (
        Registry()
        .register_keyed_factory[Database, PrimaryKey, make_primary]()
        .register_keyed_factory[Database, AnalyticsKey, make_analytics]()
        .register[OrderService]()
        .register[AnalyticsService]()
    )
    var app = Container[type_of(reg)]()
    var resolved_primary = app.resolve[Keyed[Database, PrimaryKey]]()
    assert_equal(resolved_primary.value().query(), "primary-rows", "keyed primary resolution")
    var resolved_analytics = app.resolve[Keyed[Database, AnalyticsKey]]()
    assert_equal(resolved_analytics.value().query(), "analytics-rows", "keyed analytics resolution")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(), "order:primary-rows | stats:analytics-rows", "run_demo golden output"
    )

    print("PASS test_example_keyed_providers")
