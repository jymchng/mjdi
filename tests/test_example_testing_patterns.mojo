# Per-example tests for examples/testing_patterns: the P1-08/P1-09
# patterns are verified end to end — test-registry derivation via
# overrides, value inventories, missing-value diagnostics, scope
# isolation, and lifetime assertions through cache statistics.
from std.testing import assert_equal, assert_true

from examples.testing_patterns.app import (
    Clock,
    Endpoint,
    Repo,
    Worker,
    make_clock,
    production_reg,
    repo_double,
    scope_body,
)

from mjdi import Container, Registry, with_scope
from mjdi.provider import provider_scope
from mjdi.testing import (
    assert_missing_values,
    assert_resolve_fails_with,
    assert_stats_line,
    assert_validate_runtime,
    assert_value_inventory,
)


def main() raises:
    # --- direct construction exercises of the declared structs ---
    var clock = make_clock()
    assert_equal(clock.tick, 1, "the factory builds a clock")

    var double = repo_double("https://direct")
    assert_equal(double.ping(), "ping:https://direct", "the test double is standalone-usable")

    # --- production wiring: the golden path ---
    var prod = Container[type_of(production_reg), False, True]()
    assert_value_inventory(prod, "  Endpoint: MISSING\n")
    assert_missing_values(
        prod,
        "missing runtime values (1):\n  Endpoint: MISSING\n",
    )
    assert_validate_runtime(prod, False)
    prod.set_value[Endpoint](Endpoint("https://prod"))
    assert_validate_runtime(prod, True)
    assert_equal(prod.resolve[Worker]().run(), "ping:https://prod tick=1", "the production registry wires")
    assert_stats_line(prod, "insertions=1")
    prod.close()

    # --- a missing value produces the assertable diagnostic ---
    var cold = Container[type_of(production_reg)]()
    assert_resolve_fails_with[Worker](cold, "no value has been provided")

    # --- test-registry derivation: override_value injects the double ---
    comptime double_reg = (
        Registry()
        .register_value[Endpoint]()
        .register_factory[Clock, make_clock]()
        .register[Repo, provider_scope.singleton]()
        .override_value[Repo]()
        .register[Worker]()
    )
    var test = Container[type_of(double_reg), False, True]()
    test.set_value[Endpoint](Endpoint("https://ignored"))
    test.set_value[Repo](repo_double("https://test-double"))
    assert_equal(test.resolve[Worker]().run(), "ping:https://test-double tick=1", "the override wins resolution")
    assert_stats_line(test, "constructions=1")

    # --- test-registry derivation: override changes lifetime ---
    comptime transient_reg = (
        Registry()
        .register_value[Endpoint]()
        .register_factory[Clock, make_clock]()
        .register[Repo, provider_scope.singleton]()
        .override[Repo]()
        .register[Worker]()
    )
    var transient_test = Container[type_of(transient_reg), False, True]()
    transient_test.set_value[Endpoint](Endpoint("https://t"))
    _ = transient_test.resolve[Worker]()
    _ = transient_test.resolve[Worker]()
    assert_stats_line(transient_test, "insertions=0")
    assert_stats_line(transient_test, "constructions=4")

    # --- scope isolation through with_scope (bodies close scopes) ---
    var isolated = Container[type_of(production_reg)]()
    isolated.set_value[Endpoint](Endpoint("https://scoped"))
    assert_equal(
        with_scope(isolated, scope_body),
        "ping:https://scoped tick=1",
        "the with_scope body resolves inside the scope",
    )

    print("PASS test_example_testing_patterns")
