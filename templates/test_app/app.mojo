# ===----------------------------------------------------------------------=== #
# Template: test application composition root.
# ===----------------------------------------------------------------------=== #
# The starting point for a mjdi test suite: a production registry, test
# registries derived from it by overriding selected providers, value
# inventories, runtime validation, expected-failure assertions, and the
# cache-statistics way of asserting lifetime behavior.
#
# Run from the project root:
#
#     mojo run -I . templates/test_app/app.mojo
#
# The application is self-testing: every assertion below must hold.

from std.testing import assert_equal, assert_true

from mjdi import Container, Inject, Injectable, Registry, Scope, with_scope
from mjdi.provider import provider_scope
from mjdi.testing import (
    assert_missing_values,
    assert_resolve_fails_with,
    assert_stats_line,
    assert_validate_runtime,
    assert_value_inventory,
)


# --- the production graph under test ---

struct Env(Copyable):
    """Environment configuration (a value provider)."""

    var region: String

    def __init__(out self, var region: String):
        self.region = region^

    def __init__(out self, *, copy: Self):
        self.region = copy.region


struct Gateway(Injectable, Copyable):
    """The production gateway (a singleton)."""

    var env: Inject[Env]

    def __init__(out self):
        self.env = Inject[Env]()

    def __init__(out self, *, copy: Self):
        self.env = copy.env.cloned()

    def url(self) -> String:
        return String("https://") + self.env.value().region + String(".example.internal")


struct Client(Injectable):
    """The service under test."""

    var gateway: Inject[Gateway]

    def __init__(out self):
        self.gateway = Inject[Gateway]()

    def fetch(self) -> String:
        return String("GET ") + self.gateway.value().url()


comptime production = (
    Registry()
    .register_value[Env]()
    .register[Gateway, provider_scope.singleton]()
    .register[Client]()
)


def fake_gateway(region: String) -> Gateway:
    """A pre-built test double (production registration code is NOT
    duplicated — the test registry is derived by override)."""
    var double = Gateway()
    double.env = Inject[Env](Env(region))
    return double^


# --- test registries derived from the production registry ---

comptime with_double = (
    Registry()
    .register_value[Env]()
    .register[Gateway, provider_scope.singleton]()
    .override_value[Gateway]()
    .register[Client]()
)

comptime with_transient_gateway = (
    Registry()
    .register_value[Env]()
    .register[Gateway, provider_scope.singleton]()
    .override[Gateway]()
    .register[Client]()
)


def isolated_fetch(mut scope: Scope[type_of(production)]) raises -> String:
    """One scope-isolated fetch (the guard closes the scope)."""
    return scope.resolve[Client]().fetch()


def main() raises:
    # --- the production registry works ---
    var prod = Container[type_of(production), False, True]()
    assert_value_inventory(prod, "  Env: MISSING\n")
    assert_missing_values(prod, "missing runtime values (1):\n  Env: MISSING\n")
    assert_validate_runtime(prod, False)

    prod.set_value[Env](Env("eu-west"))
    assert_validate_runtime(prod, True)
    assert_equal(prod.resolve[Client]().fetch(), "GET https://eu-west.example.internal", "production wiring")
    assert_stats_line(prod, "insertions=1")

    # --- expected failure: the precise diagnostic for an unset value ---
    var cold = Container[type_of(production)]()
    assert_resolve_fails_with[Client](cold, "no value has been provided")

    # --- a test double injected through override_value ---
    var test = Container[type_of(with_double), False, True]()
    test.set_value[Env](Env("ignored"))
    test.set_value[Gateway](fake_gateway("test"))
    assert_equal(test.resolve[Client]().fetch(), "GET https://test.example.internal", "the double wins")

    # --- a lifetime override with its effect asserted through stats ---
    var transient_test = Container[type_of(with_transient_gateway), False, True]()
    transient_test.set_value[Env](Env("t"))
    _ = transient_test.resolve[Client]()
    _ = transient_test.resolve[Client]()
    assert_stats_line(transient_test, "insertions=0")
    assert_stats_line(transient_test, "constructions=4")

    # --- scope isolation through the guard ---
    var scope_test = Container[type_of(production)]()
    scope_test.set_value[Env](Env("scoped"))
    assert_equal(
        with_scope(scope_test, isolated_fetch),
        "GET https://scoped.example.internal",
        "the scope-isolated fetch works",
    )

    print("PASS templates/test_app")

