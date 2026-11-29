# P0-10: scope semantics clarity — the provider/lifetime/scope behavior
# matrix, pinned by tests (see docs/scope-behavior-matrix.md).
#
# The matrix (verified here row by row):
#
# | provider lifetime | resolved from | behavior                     | cached in | released by      |
# |-------------------|---------------|------------------------------|-----------|------------------|
# | transient         | container     | fresh instance per resolve   | nowhere   | Mojo deinit (caller owns it) |
# | transient         | scope         | fresh instance per resolve   | nowhere   | Mojo deinit (caller owns it) |
# | singleton         | container     | one per container            | container | Container.close() |
# | singleton         | scope         | one per scope (per-context)  | scope     | Scope.close_scope() |
# | scoped            | container     | rejected (MJDI-R001)         | —         | — |
# | scoped            | scope         | one per scope                | scope     | Scope.close_scope() |
#
# Cache-ownership consequences verified:
# - a singleton resolved through a scope is NOT shared with the container's
#   singleton cache (per-context singletons; two scopes get two instances);
# - value slots are mirrored into a scope at creation; later container
#   set_value calls do not affect existing scopes; scope-level set_value
#   shadows the mirrored value for that scope only;
# - close() on one owner never releases the other owner's caches.
from std.testing import assert_equal

from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope


struct Config(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


struct Service(Injectable, Copyable):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def label(self) -> String:
        return self.config.value().label


def main() raises:
    # --- transient rows: fresh per resolve from BOTH owners, never cached ---
    comptime treg = (
        Registry()
        .register_value[Config]()
        .register[Service]()
    )
    var tapp = Container[type_of(treg), False, True]()
    tapp.set_value[Config](Config("t1"))
    _ = tapp.resolve[Service]()
    _ = tapp.resolve[Service]()
    assert_equal(tapp.stats_report().find("constructions=2") != -1, True,
        "transient from container: fresh per resolve")
    assert_equal(tapp.stats_report().find("insertions=0") != -1, True,
        "transient from container: nothing cached")
    var tscope = tapp.create_scope()
    tapp.set_value[Config](Config("t2"))
    _ = tscope.resolve[Service]()
    _ = tscope.resolve[Service]()
    assert_equal(tscope.stats_report().find("constructions=2") != -1, True,
        "transient from scope: fresh per resolve")
    assert_equal(tscope.stats_report().find("insertions=0") != -1, True,
        "transient from scope: nothing cached")
    assert_equal(tscope.resolve[Service]().label(), "t1",
        "transient resolution sees the value mirrored at scope creation (t1, not the later t2)")

    # --- singleton rows: per-context canonical instances ---
    comptime sreg = (
        Registry()
        .register_value[Config]()
        .register[Service, provider_scope.singleton]()
    )
    var sapp = Container[type_of(sreg), False, True]()
    sapp.set_value[Config](Config("container-one"))
    _ = sapp.resolve[Service]()
    _ = sapp.resolve[Service]()
    assert_equal(sapp.stats_report().find("constructions=1") != -1, True,
        "singleton from container: constructed once per container")
    var scope1 = sapp.create_scope()
    _ = scope1.resolve[Service]()
    _ = scope1.resolve[Service]()
    assert_equal(scope1.stats_report().find("constructions=1") != -1, True,
        "singleton through a scope: constructed once PER SCOPE (per-context singleton)")
    var scope2 = sapp.create_scope()
    _ = scope2.resolve[Service]()
    assert_equal(scope2.stats_report().find("constructions=1") != -1, True,
        "a second scope owns its own singleton instance")
    # The container's singleton was not shared into the scopes: the container
    # cache holds exactly one instance, each scope holds exactly one of its own.
    assert_equal(sapp.stats_report().find("insertions=1") != -1, True,
        "the container cache holds only its own canonical instance")
    assert_equal(scope1.stats_report().find("insertions=1") != -1, True,
        "scope1 cache holds only its own canonical instance")

    # --- scoped rows: rejected from the container (MJDI-R001), cached per scope ---
    comptime creg = (
        Registry()
        .register_value[Config]()
        .register[Service, provider_scope.scoped]()
    )
    var capp = Container[type_of(creg), False, True]()
    capp.set_value[Config](Config("c"))
    var rejected = False
    var reject_message = String("")
    try:
        _ = capp.resolve[Service]()
    except e:
        rejected = True
        reject_message = String(e)
    assert_equal(rejected, True, "scoped from container is rejected")
    if reject_message.find("MJDI-R001") == -1:
        raise Error("the rejection must carry MJDI-R001:\n" + reject_message)
    var cscope = capp.create_scope()
    _ = cscope.resolve[Service]()
    _ = cscope.resolve[Service]()
    assert_equal(cscope.stats_report().find("constructions=1") != -1, True,
        "scoped from scope: one canonical instance shared inside the scope")

    # --- value-slot mirroring semantics ---
    comptime vreg = (
        Registry()
        .register_value[Config]()
        .register[Service]()
    )
    var vapp = Container[type_of(vreg)]()
    vapp.set_value[Config](Config("before"))
    var vscope = vapp.create_scope()
    assert_equal(vscope.resolve[Service]().label(), "before",
        "the scope mirrors value slots set BEFORE its creation")
    vapp.set_value[Config](Config("after"))
    assert_equal(vscope.resolve[Service]().label(), "before",
        "later container set_value calls do not affect existing scopes")
    assert_equal(vapp.resolve[Service]().label(), "after",
        "the container sees its own updated value")
    vscope.set_value[Config](Config("shadow"))
    assert_equal(vscope.resolve[Service]().label(), "shadow",
        "scope-level set_value shadows the mirrored value for that scope")
    assert_equal(vapp.resolve[Service]().label(), "after",
        "the scope-level shadow does not leak into the container")

    # --- close ownership: container close does not release scope caches ---
    comptime oreg = (
        Registry()
        .register_value[Config]()
        .register[Service, provider_scope.singleton]()
    )
    var oapp = Container[type_of(oreg), True]()
    oapp.set_value[Config](Config("own"))
    var oscope = oapp.create_scope()
    _ = oscope.resolve[Service]()
    oapp.close()
    assert_equal(oscope.trace_count() == 0 or oscope.trace_event(oscope.trace_count() - 1).find("scope-close") == -1,
        True, "container close did not close the scope (independent owners)")
    assert_equal(oscope.resolve[Service]().label(), "own",
        "the scope's cached singleton survived the container close")
    oscope.close_scope()
    assert_equal(oscope.was_closed(), True, "the scope closes on its own schedule")

    print("PASS test_scope_matrix")
