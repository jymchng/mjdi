# ===----------------------------------------------------------------------=== #
# Example 10: the mixed-providers checkout application (capstone).
# ===----------------------------------------------------------------------=== #
# The checkout mini-application: every provider kind in one graph.
#
# Provider wiring in this application:
#
# | Service           | Provider kind | Lifetime |
# |-------------------|---------------|-------------------|
# | `StoreConfig`     | value         | application-supplied |
# | `IdGenerator`     | factory       | transient |
# | `Inventory`       | class         | singleton |
# | `OrderRepository` | class         | transient |
# | `ReceiptFormatter`| class         | transient, custom `create` |
# | `CheckoutService` | class         | scoped |
#
# `run_demo` opens two scopes (two shopping sessions), checks out one item
# per operation, and appends an introspection report derived from the
# registry type itself (`kind_of` / `scope_of`), showing that the provider
# set is queryable at compile time.
#
# Run from the project root:
#
#     mojo run -I . examples/mixed_providers_app/app.mojo
#

from mjdi import (
    Container,
    DependencyResolver,
    Injectable,
    Inject,
    Registry,
    provider_kind,
    provider_scope,
)
from mjdi.provider import ProviderQueryable


struct StoreConfig(Copyable):
    """Application-supplied configuration (value provider)."""

    var currency: String
    var tax_cents: Int

    def __init__(out self, var currency: String, tax_cents: Int):
        self.currency = currency^
        self.tax_cents = tax_cents

    def __init__(out self, *, copy: Self):
        self.currency = copy.currency
        self.tax_cents = copy.tax_cents


struct IdGenerator(Injectable, Copyable):
    """Transient id issuer built by a factory function."""

    var prefix: String

    def __init__(out self):
        self.prefix = String("ord")

    def __init__(out self, *, copy: Self):
        self.prefix = copy.prefix

    def order_id(self, sequence: Int) -> String:
        return self.prefix + String("-") + String(sequence)


def make_id_generator() raises -> IdGenerator:
    """The registered factory for `IdGenerator`."""
    var generator = IdGenerator()
    return generator^


struct Inventory(Injectable, Copyable):
    """Shared stock holder; one canonical instance per container."""

    var config: Inject[StoreConfig]
    var stock: Int

    def __init__(out self):
        self.config = Inject[StoreConfig]()
        self.stock = 100

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.stock = copy.stock

    def reserve(self, quantity: Int) -> String:
        return (
            String("reserved:")
            + String(quantity)
            + String("/")
            + String(self.stock)
        )


struct OrderRepository(Injectable, Copyable):
    """Transient persistence for placed orders."""

    def save(self, order_id: String, item: String) -> String:
        return String("saved:") + order_id + String(":") + item

    def __init__(out self, *, copy: Self):
        pass


struct ReceiptFormatter(Injectable, Copyable):
    """Formats receipts; derives its separator in a custom create."""

    var config: Inject[StoreConfig]
    var separator: String

    def __init__(out self):
        self.config = Inject[StoreConfig]()
        self.separator = String("")

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.separator = copy.separator

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        """Custom construction: resolve config, derive the separator."""
        var instance = Self()
        instance.config = Inject[StoreConfig](r.resolve[StoreConfig]())
        instance.separator = (
            String("--") + instance.config.value().currency + String("--")
        )
        return instance^

    def format(self, lines: String) -> String:
        return self.separator + String(" ") + lines


struct CheckoutService(Injectable, Copyable):
    """Scoped unit of work combining every provider kind."""

    var ids: Inject[IdGenerator]
    var inventory: Inject[Inventory]
    var repository: Inject[OrderRepository]
    var formatter: Inject[ReceiptFormatter]

    def __init__(out self):
        self.ids = Inject[IdGenerator]()
        self.inventory = Inject[Inventory]()
        self.repository = Inject[OrderRepository]()
        self.formatter = Inject[ReceiptFormatter]()

    def __init__(out self, *, copy: Self):
        self.ids = copy.ids.cloned()
        self.inventory = copy.inventory.cloned()
        self.repository = copy.repository.cloned()
        self.formatter = copy.formatter.cloned()

    def checkout(self, item: String, quantity: Int, sequence: Int) -> String:
        var order_id = self.ids.value().order_id(sequence)
        var reservation = self.inventory.value().reserve(quantity)
        var saved = self.repository.value().save(order_id, item)
        return self.formatter.value().format(
            order_id + String(";") + reservation + String(";") + saved
        )


def kind_label[T: Movable & Deinitable, Q: ProviderQueryable]() -> String:
    """Human-readable provider kind of `T` in `Q` (comptime comparison)."""
    comptime kind = Q.kind_of[T]()
    comptime if kind._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant():
        return String("value")
    comptime if kind._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant():
        return String("factory")
    comptime if kind._get_enum_discriminant() == provider_kind.class_provider._get_enum_discriminant():
        return String("class")
    return String("alias")


def scope_label[T: Movable & Deinitable, Q: ProviderQueryable]() -> String:
    """Human-readable provider scope of `T` in `Q` (comptime comparison)."""
    comptime scope = Q.scope_of[T]()
    comptime if scope._get_enum_discriminant() == provider_scope.transient._get_enum_discriminant():
        return String("transient")
    comptime if scope._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant():
        return String("singleton")
    return String("scoped")


def run_demo() raises -> String:
    """Two checkout scopes plus a compile-time introspection report."""
    comptime app_registry = (
        Registry()
        .register_value[StoreConfig]()
        .register_factory[IdGenerator, make_id_generator]()
        .register[Inventory, provider_scope.singleton]()
        .register[OrderRepository]()
        .register[ReceiptFormatter]()
        .register[CheckoutService, provider_scope.scoped]()
    )
    var app = Container[type_of(app_registry)]()
    app.set_value[StoreConfig](StoreConfig("usd", 80))

    # First shopping session: its own scoped CheckoutService.
    var session_one = app.create_scope()
    var receipt_one = session_one.resolve[CheckoutService]().checkout(
        "keyboard", 2, 1
    )
    var receipt_two = session_one.resolve[CheckoutService]().checkout(
        "mouse", 1, 2
    )

    # Second session: a fresh scope, therefore a fresh CheckoutService.
    var session_two = app.create_scope()
    var receipt_three = session_two.resolve[CheckoutService]().checkout(
        "cable", 2, 3
    )

    # Compile-time introspection over the registry type.
    var kinds = (
        kind_label[StoreConfig, type_of(app_registry)]()
        + String(",")
        + kind_label[IdGenerator, type_of(app_registry)]()
        + String(",")
        + kind_label[Inventory, type_of(app_registry)]()
        + String(",")
        + kind_label[OrderRepository, type_of(app_registry)]()
        + String(",")
        + kind_label[ReceiptFormatter, type_of(app_registry)]()
        + String(",")
        + kind_label[CheckoutService, type_of(app_registry)]()
    )
    var scopes = (
        scope_label[StoreConfig, type_of(app_registry)]()
        + String(",")
        + scope_label[IdGenerator, type_of(app_registry)]()
        + String(",")
        + scope_label[Inventory, type_of(app_registry)]()
        + String(",")
        + scope_label[OrderRepository, type_of(app_registry)]()
        + String(",")
        + scope_label[ReceiptFormatter, type_of(app_registry)]()
        + String(",")
        + scope_label[CheckoutService, type_of(app_registry)]()
    )

    return (
        receipt_one
        + String(" | ")
        + receipt_two
        + String(" | ")
        + receipt_three
        + String(" | kinds=")
        + kinds
        + String(" | scopes=")
        + scopes
    )


def main() raises:
    print(run_demo())
