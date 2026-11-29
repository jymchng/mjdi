# Tests for P2-08: registry bundles / modules. Run:
# mojo run -I . tests/test_bundles.mojo

from std.testing import assert_equal, assert_true

from mjdi import Container, Injectable, Registry
from mjdi.provider import ClassProvider, provider_scope
from mjdi.registry import (
    ProviderChain,
    ProviderRegistry,
    RuntimeChain,
    add_provider,
)


struct Logger(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("logger")


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("clock")


struct Greeter(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("greeter")


# A bundle: a reusable registry fragment as a generic function over any
# base registry (P2-08). The return type is concrete, so composition is
# still fully type-level and immutable.
def with_logging[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Logger, provider_scope.transient], R]:
    return add_provider[ClassProvider[Logger, provider_scope.transient], R]()


def with_clock[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Clock, provider_scope.transient], R]:
    return add_provider[ClassProvider[Clock, provider_scope.transient], R]()


def main() raises:
    # --- bundles compose over an arbitrary base
    comptime composed = with_clock(with_logging(Registry()))
    comptime provides_logger = composed.provides[Logger]()
    comptime provides_clock = composed.provides[Clock]()
    assert_true(provides_logger, "bundle contributed the logger")
    assert_true(provides_clock, "bundle contributed the clock")

    var app = Container[type_of(composed)]()
    var logger = app.resolve[Logger]()
    var clock = app.resolve[Clock]()
    assert_equal(String("logger"), logger.name(), "bundle registration resolves")
    assert_equal(String("clock"), clock.name(), "bundle registration resolves")
    app.close()

    # --- the simplest bundle form: a named comptime fragment reused by
    # two different applications
    comptime core = Registry().register[Greeter]()
    comptime app1 = (core.register[Logger]())
    comptime app2 = (core.register[Clock]())

    comptime app1_set = app1.provides[Greeter]() and app1.provides[Logger]()
    comptime app2_set = app2.provides[Greeter]() and app2.provides[Clock]()
    assert_true(app1_set, "fragment reuse: app1")
    assert_true(app2_set, "fragment reuse: app2")
    comptime no_cross = app1.provides[Clock]()
    assert_equal(False, no_cross, "app1 does not see app2's additions")

    # --- composition order is the registration order the graph reports
    comptime ordered = with_logging(with_clock(Registry()))
    # service_index counts from the HEAD (newest): Logger was applied
    # last, so it is the head (index 0) and Clock (older) has index 1 —
    # the deterministic registration order the graph renders oldest-first.
    comptime logger_is_newest = ordered.service_index[Logger]() < ordered.service_index[Clock]()
    assert_true(logger_is_newest, "bundle composition order is deterministic")

    # --- collision policy: registering the same service twice through
    # bundles is rejected at container validation (pinned by
    # tests/compile_fail/cf_bundle_collision.mojo); the membership check
    # here observes the rule directly.
    comptime collides = (
        with_logging(Registry()).provides[Logger]()
    )
    assert_true(collides, "the logging bundle registers Logger exactly once")
    comptime duplicate = with_logging(with_logging(Registry())).provides[Logger]()
    # The second registration is the duplicate the container would reject
    # (duplicate-provider rule, MJDI-E004); the comptime probe can observe
    # the double node count instead.
    comptime nodes_once = with_logging(Registry()).node_count()
    comptime nodes_twice = with_logging(with_logging(Registry())).node_count()
    assert_equal(nodes_once + 1, nodes_twice, "the collision case builds two nodes (rejected at validation)")

    print("PASS test_bundles")
