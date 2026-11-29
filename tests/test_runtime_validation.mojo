# Tests for runtime value ergonomics (P1-06) and strict startup validation
# (P1-07): the value-provider inventory, missing-value reporting, and
# `validate_runtime()` — including the guarantee that inspection never
# constructs services or runs factories — plus the mjdi.testing assertion
# helpers that pin these behaviors in user tests.
from std.testing import assert_equal, assert_true

from mjdi import (
    Container,
    Inject,
    Injectable,
    Registry,
)
from mjdi.testing import (
    assert_missing_values,
    assert_resolve_fails_with,
    assert_validate_runtime,
    assert_value_inventory,
)
from mjdi.provider import provider_scope


struct Endpoint(Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct Retries(Copyable):
    var n: Int
    def __init__(out self, var n: Int):
        self.n = n
    def __init__(out self, *, copy: Self):
        self.n = copy.n


struct Client(Injectable):
    var endpoint: Inject[Endpoint]
    var retries: Inject[Retries]
    def __init__(out self):
        self.endpoint = Inject[Endpoint]()
        self.retries = Inject[Retries]()
    def describe(self) -> String:
        return self.endpoint.value().url + String(" retries=") + String(self.retries.value().n)


# A factory-side-effect probe is unnecessary: the cache-statistics
# counters (constructions / factory_runs) prove inspection is inert — see
# section E below, which uses a `collect_stats=True` container.


struct Shard(Copyable):
    var id: Int
    def __init__(out self, var id: Int):
        self.id = id
    def __init__(out self, *, copy: Self):
        self.id = copy.id


def make_shard() raises -> Shard:
    return Shard(7)


comptime app_reg = (
    Registry()
    .register_value[Endpoint]()
    .register_value[Retries]()
    .register[Client]()
    .register_factory[Shard, make_shard]()
)


def main() raises:
    var app = Container[type_of(app_reg)]()

    # --- A. the inventory identifies every registered value provider with
    # --- its set/MISSING status, before any value is supplied ---
    assert_equal(
        app.value_inventory(),
        "  Endpoint: MISSING\n  Retries: MISSING\n",
        "the inventory lists every value provider with its status",
    )
    assert_equal(app.missing_value_count(), 2, "both values are missing")
    assert_equal(
        app.missing_values(),
        "missing runtime values (2):\n  Endpoint: MISSING\n  Retries: MISSING\n",
        "missing-value reports are actionable and typed",
    )

    # --- B. validate_runtime reports the problems with a structured result ---
    var verdict = app.validate_runtime()
    assert_true(not verdict.valid, "the container is not runtime-valid yet")
    assert_equal(verdict.problem_count, 2, "one problem per missing value")
    assert_true(verdict.report.find("Endpoint") >= 0, "the report names the missing types")

    # --- C. supplying one value updates the inventory and the verdict ---
    app.set_value[Endpoint](Endpoint(String("db://prod")))
    assert_equal(
        app.value_inventory(),
        "  Endpoint: set\n  Retries: MISSING\n",
        "the inventory updates as values are supplied",
    )
    assert_equal(app.missing_value_count(), 1, "one value remains missing")
    var verdict2 = app.validate_runtime()
    assert_true(not verdict2.valid, "still not valid")
    assert_equal(verdict2.problem_count, 1, "one problem remains")

    # --- D. all values supplied: valid, and resolution works ---
    app.set_value[Retries](Retries(3))
    assert_equal(app.missing_values(), "", "no missing values remain")
    assert_equal(
        app.value_inventory(),
        "  Endpoint: set\n  Retries: set\n",
        "the inventory reports every value as set",
    )
    var verdict3 = app.validate_runtime()
    assert_true(verdict3.valid, "runtime validation passes once values are supplied")
    assert_equal(verdict3.problem_count, 0, "no problems remain")
    assert_equal(app.resolve[Client]().describe(), "db://prod retries=3", "resolution works after validation")

    # --- E. inspection is inert: inventories and validation never
    # --- construct services or run factories (proved by the cache
    # --- statistics of a stats-collecting container) ---
    var probe = Container[type_of(app_reg), False, True]()
    _ = probe.value_inventory()
    _ = probe.missing_values()
    _ = probe.missing_value_count()
    _ = probe.validate_runtime()
    assert_equal(
        probe.stats_report(),
        "hits=0 misses=0 constructions=0 insertions=0 releases=0 factory_runs=0 scope_creations=0",
        "inspection never constructed services or ran factories",
    )

    # --- F. missing values surface at resolution with the standard
    # --- diagnostic (the deferred failure path validate_runtime avoids) ---
    var cold = Container[type_of(app_reg)]()
    assert_resolve_fails_with[Client](cold, "no value has been provided")

    # --- G. the mjdi.testing helpers pin these behaviors ---
    var helper_app = Container[type_of(app_reg)]()
    assert_value_inventory(helper_app, "  Endpoint: MISSING\n  Retries: MISSING\n")
    assert_missing_values(
        helper_app,
        "missing runtime values (2):\n  Endpoint: MISSING\n  Retries: MISSING\n",
    )
    assert_validate_runtime(helper_app, False)
    helper_app.set_value[Endpoint](Endpoint(String("a")))
    helper_app.set_value[Retries](Retries(1))
    assert_missing_values(helper_app, "")
    assert_validate_runtime(helper_app, True)

    # --- H. scopes mirror the same surface ---
    var scope = app.create_scope()
    assert_equal(scope.missing_values(), "", "values mirrored into the scope")
    assert_true(scope.validate_runtime().valid, "the scope validates as runtime-valid")
    scope.close_scope()

    # --- I. close() releases caches; validate_runtime stays about values
    # --- (closing does not invalidate the container — see
    # --- docs/construction-ordering.md for the close contract) ---
    app.close()
    assert_true(app.validate_runtime().valid, "value slots survive close(); the container stays valid")

    print("PASS test_runtime_validation")
