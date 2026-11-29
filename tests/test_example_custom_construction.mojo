# Per-example tests for examples/custom_construction: golden demo output
# and both branches of the clamping create override.
from std.testing import assert_equal

from examples.custom_construction.app import HttpGateway, RetryConfig, run_demo

from mjdi import Container, Registry


def main() raises:
    # RetryConfig is a plain value with two fields.
    var config = RetryConfig(4, 30)
    assert_equal(config.max_attempts, 4, "config stores max_attempts")
    assert_equal(config.base_delay_ms, 30, "config stores base_delay_ms")

    comptime reg = (
        Registry()
        .register_value[RetryConfig]()
        .register[HttpGateway]()
    )
    var app = Container[type_of(reg)]()

    # A generous budget is clamped to the gateway ceiling of 5 by the
    # custom create override.
    app.set_value[RetryConfig](RetryConfig(8, 50))
    var clamped = app.resolve[HttpGateway]()
    assert_equal(clamped.effective_attempts, 5, "create clamps to the ceiling")
    assert_equal(clamped.attempt_plan(), "attempts=5 delay=50", "plan reflects the clamp")

    # A modest budget passes through the override unchanged.
    app.set_value[RetryConfig](RetryConfig(3, 120))
    var passthrough = app.resolve[HttpGateway]()
    assert_equal(passthrough.effective_attempts, 3, "create keeps small budgets")
    assert_equal(passthrough.attempt_plan(), "attempts=3 delay=120", "plan reflects the config")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "attempts=5 delay=50 | attempts=3 delay=120",
        "run_demo golden output",
    )

    print("PASS test_example_custom_construction")
