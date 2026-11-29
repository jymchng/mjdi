# Per-example tests for examples/bundled_modules: golden demo output
# plus direct exercises of every struct and function declared in the
# example module.
from std.testing import assert_equal, assert_true

from examples.bundled_modules.app import (
    Clock,
    Logger,
    Reporter,
    make_reporter,
    run_demo,
    with_clock,
    with_logging,
)

from mjdi import Container, Registry
from mjdi.registry import add_provider
from mjdi.provider import ClassProvider, provider_scope


def main() raises:
    # Standalone services construct directly.
    var logger = Logger()
    assert_equal(logger.log(), "log", "direct logger")
    var clock = Clock()
    assert_equal(clock.now(), "t0", "direct clock")
    assert_equal(make_reporter().report(), "report", "reporter factory")

    # The bundles extend an arbitrary base: membership is observable.
    comptime composed = with_logging(with_clock(Registry()))
    assert_true(composed.provides[Logger](), "logging bundle contributed")
    assert_true(composed.provides[Clock](), "clock bundle contributed")

    # add_provider is the underlying primitive: applying it directly
    # yields the same membership as the bundle.
    comptime manual = add_provider[
        ClassProvider[Clock, provider_scope.transient], Registry
    ]()
    assert_true(manual.provides[Clock](), "add_provider extends the base")

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "log | t0 | report", "run_demo golden output")

    print("PASS test_example_bundled_modules")
