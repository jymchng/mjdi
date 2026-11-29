# Per-example tests for examples/mixed_providers_app: golden demo output,
# receipts from two scopes, the factory and custom-create paths, and the
# compile-time introspection helpers.
from std.testing import assert_equal

from examples.mixed_providers_app.app import (
    CheckoutService,
    IdGenerator,
    Inventory,
    OrderRepository,
    ReceiptFormatter,
    StoreConfig,
    kind_label,
    make_id_generator,
    run_demo,
    scope_label,
)

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    comptime reg = (
        Registry()
        .register_value[StoreConfig]()
        .register_factory[IdGenerator, make_id_generator]()
        .register[Inventory, provider_scope.singleton]()
        .register[OrderRepository]()
        .register[ReceiptFormatter]()
        .register[CheckoutService, provider_scope.scoped]()
    )
    var app = Container[type_of(reg)]()
    app.set_value[StoreConfig](StoreConfig("usd", 80))

    # The factory and the custom create paths both participate in wiring.
    var generator = make_id_generator()
    assert_equal(generator.order_id(9), "ord-9", "factory builds id generators")

    var formatter = app.resolve[ReceiptFormatter]()
    assert_equal(
        formatter.format("ord-9"),
        "--usd-- ord-9",
        "custom create derived the separator from the config",
    )

    # Scoped checkout service: one per shopping session (scope).
    var session = app.create_scope()
    var checkout = session.resolve[CheckoutService]()

    # The singleton inventory can be resolved and called directly.
    var inventory = session.resolve[Inventory]()
    assert_equal(inventory.reserve(3), "reserved:3/100", "inventory reserves from stock")
    assert_equal(
        checkout.checkout("keyboard", 2, 1),
        "--usd-- ord-1;reserved:2/100;saved:ord-1:keyboard",
        "checkout composes every provider kind",
    )
    assert_equal(
        checkout.checkout("mouse", 1, 2),
        "--usd-- ord-2;reserved:1/100;saved:ord-2:mouse",
        "the scoped service stays cached within its scope",
    )
    session.close_scope()

    # Compile-time introspection helpers over the registry type.
    assert_equal(kind_label[StoreConfig, type_of(reg)](), "value", "config introspects as value provider")
    assert_equal(kind_label[IdGenerator, type_of(reg)](), "factory", "generator introspects as factory provider")
    assert_equal(kind_label[Inventory, type_of(reg)](), "class", "inventory introspects as class provider")
    assert_equal(scope_label[Inventory, type_of(reg)](), "singleton", "inventory introspects as singleton")
    assert_equal(scope_label[CheckoutService, type_of(reg)](), "scoped", "checkout introspects as scoped")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "--usd-- ord-1;reserved:2/100;saved:ord-1:keyboard"
        + " | --usd-- ord-2;reserved:1/100;saved:ord-2:mouse"
        + " | --usd-- ord-3;reserved:2/100;saved:ord-3:cable"
        + " | kinds=value,factory,class,class,class,class"
        + " | scopes=transient,transient,singleton,transient,transient,scoped",
        "run_demo golden output",
    )

    print("PASS test_example_mixed_providers_app")
