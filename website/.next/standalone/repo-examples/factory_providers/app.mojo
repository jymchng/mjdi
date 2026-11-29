# ===----------------------------------------------------------------------=== #
# Example 03: construction delegated to factory functions.
# ===----------------------------------------------------------------------=== #
# Factory providers: construction logic owned by a plain function.
#
# `Connection` is produced by `connect_primary` instead of mjdi's default
# wiring — useful when construction needs logic that does not fit the
# default `Injectable` path. The factory runs at runtime, once per
# resolution: every `resolve[Connection]()` produces a fresh instance with
# its own state. `QueryService` consumes the connection like any other
# dependency.
#
# A factory that raises propagates the error to the resolver (exercised by
# `failing_connect` in the per-example tests).
#
# Run from the project root:
#
#     mojo run -I . examples/factory_providers/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry


struct Connection(Injectable):
    """A connection with per-instance state (fresh on every resolve)."""

    var handled_queries: Int

    def __init__(out self):
        self.handled_queries = 0

    def handle(mut self, query: String) -> String:
        self.handled_queries += 1
        return String("ok:") + query + String(":") + String(self.handled_queries)


def connect_primary() raises -> Connection:
    """The registered factory: builds the primary connection."""
    var connection = Connection()
    return connection^


def failing_connect() raises -> Connection:
    """An unhealthy factory; its error propagates to the resolver."""
    raise Error("primary datastore unreachable")


struct QueryService(Injectable):
    """Consumes the factory-provided connection."""

    var connection: Inject[Connection]

    def run(mut self, query: String) -> String:
        return self.connection.value().handle(query)


def run_demo() raises -> String:
    """Resolves through a factory and shows per-resolve freshness."""
    comptime app_registry = (
        Registry()
        .register_factory[Connection, connect_primary]()
        .register[QueryService]()
    )
    var app = Container[type_of(app_registry)]()

    # One service instance: its connection keeps counting across queries.
    var service = app.resolve[QueryService]()
    var part_a = service.run("users")
    var part_b = service.run("orders")

    # A second resolution wires a FRESH connection: the counter restarts.
    var fresh_service = app.resolve[QueryService]()
    var fresh = fresh_service.run("cache")

    return part_a + String(" | ") + part_b + String(" | ") + fresh


def main() raises:
    print(run_demo())
