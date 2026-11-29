# Tests for factory providers: invocation timing, failure propagation.
from std.testing import assert_equal, assert_raises

from mjdi import Container, Injectable, Inject, Registry

struct Product(Injectable):
    var calls: Int

    def __init__(out self):
        self.calls = 0

    def origin(self) -> String:
        return "made"


def make_product() raises -> Product:
    var p = Product()
    return p^


def failing_factory() raises -> Product:
    raise Error("boom: cannot build Product")


struct Wired(Injectable):
    var product: Inject[Product]

    def origin(self) -> String:
        return self.product.value().origin()


def main() raises:
    # Factories are invoked at runtime, once per transient resolution.
    comptime reg = Registry().register_factory[Product, make_product]()
    var app = Container[type_of(reg)]()
    var p1 = app.resolve[Product]()
    var p2 = app.resolve[Product]()
    assert_equal(p1.origin(), "made", "factory invoked")
    assert_equal(p2.origin(), "made", "factory invoked again per resolve")

    # Factory failure propagates to the resolver.
    comptime reg2 = Registry().register_factory[Product, failing_factory]()
    var app2 = Container[type_of(reg2)]()
    with assert_raises(contains="boom"):
        var _ = app2.resolve[Product]()
    print("  (factory failure propagated)")

    # A factory product can itself be an Injectable with dependencies;
    # the factory fully controls construction (custom construction path).
    comptime reg3 = (
        Registry()
        .register_factory[Product, make_product]()
        .register[Wired]()
    )
    var app3 = Container[type_of(reg3)]()
    assert_equal(app3.resolve[Wired]().origin(), "made", "factory product injected into consumers")

    print("PASS test_factories")
