# Per-example tests for examples/layered_app: golden demo output plus
# per-layer resolution and the validator's rejection branch.
from std.testing import assert_equal

from examples.layered_app.app import (
    AppConfig,
    HttpController,
    OrderRepository,
    OrderService,
    SqlGateway,
    Validator,
    run_demo,
)

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    comptime reg = (
        Registry()
        .register_value[AppConfig]()
        .register[SqlGateway, provider_scope.singleton]()
        .register[OrderRepository]()
        .register[Validator]()
        .register[OrderService]()
        .register[HttpController]()
    )
    var app = Container[type_of(reg)]()
    app.set_value[AppConfig](AppConfig("db://orders"))

    # Every layer can also be resolved and exercised on its own.
    var gateway = app.resolve[SqlGateway]()
    assert_equal(gateway.execute("ping"), "db:ping", "gateway executes statements")

    var repository = app.resolve[OrderRepository]()
    assert_equal(repository.save("order-7"), "db:insert order-7", "repository sits above the gateway")

    var validator = app.resolve[Validator]()
    assert_equal(validator.check("order-7"), "valid", "validator accepts references")

    var service = app.resolve[OrderService]()
    assert_equal(service.place("order-8"), "valid;db:insert order-8", "service composes validation and persistence")

    # One resolve wires the whole stack, bottom to top.
    var controller = app.resolve[HttpController]()
    assert_equal(controller.post("order-42"), "controller>valid;db:insert order-42", "controller drives the full chain")

    # The validator's rejection branch for empty references.
    assert_equal(validator.check(""), "rejected", "empty references are rejected")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "controller>valid;db:insert order-42",
        "run_demo golden output",
    )

    print("PASS test_example_layered_app")
