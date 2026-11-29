# Tests for provider scopes and lifetimes: singleton, transient, scoped.
from std.testing import assert_equal

from mjdi import Container, Injectable, Inject, Registry, Scope
from mjdi.provider import provider_scope


# A value-provided configuration; services capture its value when they are
# CONSTRUCTED, which makes construction timing observable.
struct Config(Copyable):
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct DbService(Injectable, Copyable):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def url(self) -> String:
        return self.config.value().url


def main() raises:
    # --- transient: every resolution constructs anew ---
    comptime treg = (
        Registry()
        .register_value[Config]()
        .register[DbService, provider_scope.transient]()
    )
    var tapp = Container[type_of(treg)]()
    tapp.set_value[Config](Config("db://one"))
    assert_equal(tapp.resolve[DbService]().url(), "db://one", "transient resolves")
    tapp.set_value[Config](Config("db://two"))
    assert_equal(tapp.resolve[DbService]().url(), "db://two", "transient re-constructs on each resolve")

    # --- singleton: one canonical construction per container ---
    comptime sreg = (
        Registry()
        .register_value[Config]()
        .register[DbService, provider_scope.singleton]()
    )
    var sapp = Container[type_of(sreg)]()
    sapp.set_value[Config](Config("db://one"))
    var first = sapp.resolve[DbService]()
    assert_equal(first.url(), "db://one", "singleton first resolution")
    sapp.set_value[Config](Config("db://changed"))
    var second = sapp.resolve[DbService]()
    assert_equal(second.url(), "db://one", "singleton was constructed only once")
    assert_equal(sapp.resolve[DbService]().url(), "db://one", "singleton stable across resolutions")

    # Singleton identity: consumers receive copies of the canonical instance
    # (value semantics), verified through an identical URL each time.
    assert_equal(second.url(), first.url(), "singleton copies share canonical construction")

    # --- scoped: one canonical construction per scope ---
    comptime creg = (
        Registry()
        .register_value[Config]()
        .register[DbService, provider_scope.scoped]()
    )
    var capp = Container[type_of(creg)]()
    capp.set_value[Config](Config("db://request-1"))

    var scope1 = capp.create_scope()
    assert_equal(scope1.resolve[DbService]().url(), "db://request-1", "scoped resolves in scope")
    capp.set_value[Config](Config("db://request-2"))
    assert_equal(scope1.resolve[DbService]().url(), "db://request-1", "scoped cached within scope")

    var scope2 = capp.create_scope()
    assert_equal(scope2.resolve[DbService]().url(), "db://request-2", "scopes are independent")

    scope1.close_scope()
    # The cached instance was released: after providing a new value on the
    # scope itself, the next resolve re-constructs and sees it.
    scope1.set_value[Config](Config("db://request-3"))
    assert_equal(scope1.resolve[DbService]().url(), "db://request-3", "close_scope releases cached instances")

    print("PASS test_scopes")
