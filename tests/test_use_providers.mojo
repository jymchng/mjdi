# Tests for the third-party registration family: use_value, use_provider,
# and cached (singleton/scoped) factory scopes.
from std.testing import assert_equal, assert_raises

from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_kind, provider_scope


# --- third-party-style types: none of these conform to Injectable ---


struct ExtConfig(Copyable):
    """External configuration value, as another library would define it."""
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct ExtPool(Copyable):
    """External pool object; cached lifetimes hand out copies of it."""
    var stamp: Int

    def __init__(out self, stamp: Int):
        self.stamp = stamp

    def __init__(out self, *, copy: Self):
        self.stamp = copy.stamp

    def restamp(mut self, stamp: Int):
        self.stamp = stamp


struct ExtConn:
    """External connection that is NOT Copyable (transient factory only)."""
    var id: Int

    def __init__(out self):
        self.id = 0

    def touch(mut self):
        self.id += 1


def make_pool() raises -> ExtPool:
    """Provider function for the external pool."""
    var pool = ExtPool(7)
    return pool^


def make_conn() raises -> ExtConn:
    """Provider function for the non-Copyable external connection."""
    var conn = ExtConn()
    return conn^


def failing_pool_factory() raises -> ExtPool:
    """An unhealthy provider function; its error propagates."""
    raise Error("ext pool unavailable")


# A consumer service injects the third-party types like any other dependency.
struct ExtService(Injectable):
    var config: Inject[ExtConfig]
    var pool: Inject[ExtPool]

    def report(self) -> String:
        return self.config.value().url + String(" pool=") + String(self.pool.value().stamp)


def main() raises:
    # --- use_value: value-provider semantics for an external type ---
    comptime vreg = Registry().use_value[ExtConfig]()
    var vapp = Container[type_of(vreg)]()
    assert_equal(vapp.has_value[ExtConfig](), False, "use_value starts with an empty slot")
    vapp.set_value[ExtConfig](ExtConfig("ext://third-party"))
    assert_equal(vapp.has_value[ExtConfig](), True, "set_value fills the slot")
    assert_equal(vapp.resolve[ExtConfig]().url, "ext://third-party", "use_value resolves the supplied value")

    # --- use_provider transient: fresh product per resolution ---
    comptime treg = Registry().use_provider[ExtConn, make_conn]()
    var tapp = Container[type_of(treg)]()
    var conn_a = tapp.resolve[ExtConn]()
    conn_a.touch()
    conn_a.touch()
    assert_equal(conn_a.id, 2, "transient product is owned and mutable")
    var conn_b = tapp.resolve[ExtConn]()
    assert_equal(conn_b.id, 0, "each transient resolution constructs afresh")
    assert_equal(tapp.has_value[ExtConn](), False, "transient factory fills no slot")

    # --- use_provider singleton: one canonical product per container ---
    comptime sreg = Registry().use_provider[ExtPool, make_pool, provider_scope.singleton]()
    var sapp = Container[type_of(sreg)]()
    assert_equal(sapp.has_value[ExtPool](), False, "factory is not invoked at container construction")
    var first = sapp.resolve[ExtPool]()
    assert_equal(first.stamp, 7, "factory produced the canonical product")
    assert_equal(sapp.has_value[ExtPool](), True, "canonical product is cached in the slot")
    first.restamp(99)
    var second = sapp.resolve[ExtPool]()
    assert_equal(second.stamp, 7, "later resolutions are copies of the canonical")
    assert_equal(sapp.resolve[ExtPool]().stamp, 7, "canonical stays stable across resolutions")

    # --- use_provider scoped: one canonical product per scope ---
    comptime creg = Registry().use_provider[ExtPool, make_pool, provider_scope.scoped]()
    var capp = Container[type_of(creg)]()
    assert_equal(capp.has_value[ExtPool](), False, "scoped product never caches in the container")
    var scope_one = capp.create_scope()
    var in_scope = scope_one.resolve[ExtPool]()
    assert_equal(in_scope.stamp, 7, "scoped factory product resolves inside the scope")
    in_scope.restamp(42)
    assert_equal(scope_one.resolve[ExtPool]().stamp, 7, "the scope serves copies of its canonical")
    scope_one.close_scope()
    var renewed = scope_one.resolve[ExtPool]()
    assert_equal(renewed.stamp, 7, "close_scope releases the cached product; the next resolve re-constructs")

    # --- register_factory with an explicit cached scope (own-type spelling) ---
    comptime rreg = Registry().register_factory[ExtPool, make_pool, provider_scope.singleton]()
    var rapp = Container[type_of(rreg)]()
    assert_equal(rapp.resolve[ExtPool]().stamp, 7, "cached register_factory resolves")
    assert_equal(rapp.has_value[ExtPool](), True, "cached register_factory fills the slot")

    # --- failure propagation through use_provider ---
    comptime freg = Registry().use_provider[ExtPool, failing_pool_factory]()
    var fapp = Container[type_of(freg)]()
    with assert_raises(contains="ext pool unavailable"):
        var _ = fapp.resolve[ExtPool]()
    print("  (use_provider failure propagated)")

    # --- third-party types wire into Injectable services ---
    comptime wreg = (
        Registry()
        .use_value[ExtConfig]()
        .use_provider[ExtPool, make_pool, provider_scope.singleton]()
        .register[ExtService]()
    )
    var wapp = Container[type_of(wreg)]()
    wapp.set_value[ExtConfig](ExtConfig("ext://wired"))
    assert_equal(wapp.resolve[ExtService]().report(), "ext://wired pool=7", "third-party dependencies wire into Injectable services")

    # --- compile-time introspection of use_* registrations ---
    comptime assert wreg.kind_of[ExtPool]()._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant(), "use_provider registers a factory kind"
    comptime assert wreg.scope_of[ExtPool]()._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant(), "cached factory reports its scope"
    comptime assert wreg.kind_of[ExtConfig]()._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant(), "use_value registers a value kind"

    print("PASS test_use_providers")
