# ===----------------------------------------------------------------------=== #
# Example 12: testing patterns — test registries, overrides, guards.
# ===----------------------------------------------------------------------=== #
# The developer-experience showcase for testing mjdi applications
# (P1-08/P1-09). Compile-time-first DI makes test setup a *registry
# composition* problem, so the patterns here are:
#
# - derive a TEST REGISTRY from the production registry by overriding
#   selected providers (`override_value` with a pre-built test double,
#   `override_factory`, `override` with a different lifetime) — production
#   registration code is never duplicated;
# - register TEST VALUES and assert the value inventory / missing-value
#   state up front (`validate_runtime`);
# - isolate a unit of work with the `with_scope` lexical guard;
# - test singleton / transient / scoped behavior with cache statistics
#   (`collect_stats=True`) instead of ad-hoc counters;
# - test lifecycle behavior with the lifecycle trace (`traced=True`);
# - expect runtime failure diagnostics precisely
#   (`assert_resolve_fails_with`).
#
# Run from the project root:
#
#     mojo run -I . examples/testing_patterns/app.mojo
#

from mjdi import (
    Container,
    Inject,
    Injectable,
    Registry,
    Scope,
    with_scope,
)
from mjdi.testing import (
    assert_missing_values,
    assert_resolve_fails_with,
    assert_stats_line,
    assert_validate_runtime,
    assert_value_inventory,
)
from mjdi.provider import provider_scope


struct Endpoint(Copyable):
    """Production configuration supplied at runtime (a value provider)."""

    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct Clock(Copyable):
    """A factory-provided clock (factories own construction)."""

    var tick: Int

    def __init__(out self, var tick: Int):
        self.tick = tick

    def __init__(out self, *, copy: Self):
        self.tick = copy.tick


def make_clock() raises -> Clock:
    return Clock(1)


struct Repo(Injectable, Copyable):
    """The service under test; the endpoint is injected."""

    var endpoint: Inject[Endpoint]

    def __init__(out self):
        self.endpoint = Inject[Endpoint]()

    def __init__(out self, *, copy: Self):
        self.endpoint = copy.endpoint.cloned()

    def ping(self) -> String:
        return String("ping:") + self.endpoint.value().url


struct Worker(Injectable):
    """A transient consumer (fresh instance per resolution)."""

    var repo: Inject[Repo]
    var clock: Inject[Clock]

    def __init__(out self):
        self.repo = Inject[Repo]()
        self.clock = Inject[Clock]()

    def run(self) -> String:
        return self.repo.value().ping() + String(" tick=") + String(self.clock.value().tick)


# The PRODUCTION registry: the starting point every test registry below
# is derived from — no production registration code is duplicated in tests.
comptime production_reg = (
    Registry()
    .register_value[Endpoint]()
    .register_factory[Clock, make_clock]()
    .register[Repo, provider_scope.singleton]()
    .register[Worker]()
)


# A frozen test double for Repo: injected through override_value.
def repo_double(url: String) -> Repo:
    var double = Repo()
    double.endpoint = Inject[Endpoint](Endpoint(url))
    return double^


def scope_body(mut scope: Scope[type_of(production_reg)]) raises -> String:
    """Runs inside `with_scope`: resolves the worker in the scope."""
    return scope.resolve[Worker]().run()


def main() raises:
    # --- 1. the production registry works as shipped ---
    var prod = Container[type_of(production_reg)]()
    assert_value_inventory(prod, "  Endpoint: MISSING\n")
    prod.set_value[Endpoint](Endpoint("https://prod"))
    assert_validate_runtime(prod, True)
    print("production:", prod.resolve[Worker]().run())

    # --- 2. test registry via override_value: a pre-built double ---
    comptime double_reg = (
        Registry()
        .register_value[Endpoint]()
        .register_factory[Clock, make_clock]()
        .register[Repo, provider_scope.singleton]()
        .override_value[Repo]()
        .register[Worker]()
    )
    var test = Container[type_of(double_reg)]()
    test.set_value[Endpoint](Endpoint("https://ignored"))
    test.set_value[Repo](repo_double("https://test-double"))
    print("override-value:", test.resolve[Worker]().run())

    # --- 3. test registry via override: lifetime surgery for a test ---
    comptime transient_reg = (
        Registry()
        .register_value[Endpoint]()
        .register_factory[Clock, make_clock]()
        .register[Repo, provider_scope.singleton]()
        .override[Repo]()
        .register[Worker]()
    )
    var transient_test = Container[type_of(transient_reg), False, True]()
    transient_test.set_value[Endpoint](Endpoint("https://transient"))
    # With Repo overridden to transient, every worker resolves a fresh repo
    # (no cache insertions prove the lifetime change took effect).
    _ = transient_test.resolve[Worker]()
    assert_stats_line(transient_test, "insertions=0")
    print("override-lifetime: fresh repo per worker (insertions=0)")

    # --- 4. missing values are reported before any service constructs ---
    var cold = Container[type_of(production_reg)]()
    assert_missing_values(cold, "missing runtime values (1):\n  Endpoint: MISSING\n")
    assert_validate_runtime(cold, False)
    print("missing-value-check: validate_runtime catches the unset endpoint")

    # --- 5. failure diagnostics are precise and assertable ---
    assert_resolve_fails_with[Worker](cold, "no value has been provided")
    print("failure-diagnostics: the missing-value diagnostic is assertable")

    # --- 6. scope isolation with the with_scope guard ---
    var isolated = Container[type_of(production_reg)]()
    isolated.set_value[Endpoint](Endpoint("https://scoped"))
    var scoped_result = with_scope(isolated, scope_body)
    print("with-scope:", scoped_result)

    # --- 7. singleton behavior pinned by cache statistics ---
    var counting = Container[type_of(production_reg), False, True]()
    counting.set_value[Endpoint](Endpoint("https://counted"))
    _ = counting.resolve[Worker]()
    _ = counting.resolve[Worker]()
    assert_stats_line(counting, "hits=2")
    assert_stats_line(counting, "insertions=1")
    print("singleton-stats: one construction, one cached hit for the second worker")

    # --- 8. transient behavior pinned by construction counters ---
    assert_stats_line(counting, "constructions=3")
    print("transient-stats: workers construct fresh every time (constructions=3)")

    print("PASS examples/testing_patterns")

