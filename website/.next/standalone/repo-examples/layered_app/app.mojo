# ===----------------------------------------------------------------------=== #
# Example 08: a layered application wired across four levels.
# ===----------------------------------------------------------------------=== #
# A layered application: four levels of dependencies, one resolve call.
#
#     HttpController -> OrderService -> OrderRepository -> SqlGateway
#                        |-> Validator
#
# The application only ever resolves `HttpController`; mjdi constructs the
# entire chain transitively, wiring every `Inject` field along the way.
# Lifetimes are mixed deliberately:
#
# - `SqlGateway` is a singleton (one connection handle per container),
# - `Validator`, `OrderRepository`, `OrderService`, `HttpController` are
#   transient (fresh per request),
#
# and `validate_registry` is invoked explicitly to show that graph
# validation (missing providers, duplicates, lifetime conflicts) can be run
# before the container is even constructed. `Container` runs the same
# validation in its constructor.
#
# Run from the project root:
#
#     mojo run -I . examples/layered_app/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry, validate_registry
from mjdi.provider import provider_scope


struct AppConfig(Copyable):
    """Database endpoint configuration."""

    var dsn: String

    def __init__(out self, var dsn: String):
        self.dsn = dsn^

    def __init__(out self, *, copy: Self):
        self.dsn = copy.dsn


struct SqlGateway(Injectable, Copyable):
    """Lowest level: executes statements against the database."""

    var config: Inject[AppConfig]

    def __init__(out self):
        self.config = Inject[AppConfig]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def execute(self, statement: String) -> String:
        return String("db:") + statement


struct OrderRepository(Injectable):
    """Persistence for orders, above the raw gateway."""

    var gateway: Inject[SqlGateway]

    def save(self, order_ref: String) -> String:
        return self.gateway.value().execute(String("insert ") + order_ref)


struct Validator(Injectable):
    """Domain rule check consumed alongside the repository."""

    def check(self, order_ref: String) -> String:
        if order_ref.byte_length() > 0:
            return String("valid")
        return String("rejected")


struct OrderService(Injectable):
    """Business level: validates, then persists."""

    var repository: Inject[OrderRepository]
    var validator: Inject[Validator]

    def place(self, order_ref: String) -> String:
        var verdict = self.validator.value().check(order_ref)
        var saved = self.repository.value().save(order_ref)
        return verdict + String(";") + saved


struct HttpController(Injectable):
    """Entry point: one resolve wires the whole layer stack."""

    var service: Inject[OrderService]

    def post(self, order_ref: String) -> String:
        return String("controller>") + self.service.value().place(order_ref)


def run_demo() raises -> String:
    """Validates the graph explicitly, then serves one request."""
    comptime app_registry = (
        Registry()
        .register_value[AppConfig]()
        .register[SqlGateway, provider_scope.singleton]()
        .register[OrderRepository]()
        .register[Validator]()
        .register[OrderService]()
        .register[HttpController]()
    )

    # Explicit compile-time validation (Container runs this too).
    validate_registry[type_of(app_registry)]()

    var app = Container[type_of(app_registry)]()
    app.set_value[AppConfig](AppConfig("db://orders"))
    return app.resolve[HttpController]().post("order-42")


def main() raises:
    print(run_demo())
