# Tests for P2-01 / P2-02: named/keyed registrations and qualified
# dependencies. Run: mojo run -I . tests/test_keyed.mojo

from std.testing import assert_equal, assert_true

from mjdi import Container, DefaultKey, Inject, Injectable, Keyed, Registry
from mjdi.keyed import is_default_key, qualified_name
from mjdi.provider import is_singleton_scope, provider_kind, provider_scope


struct PrimaryKey: pass
struct AnalyticsKey: pass


struct Database(Injectable, Copyable):
    var _tag: String
    def __init__(out self):
        self._tag = String("primary")
    def __init__(out self, tag: String):
        self._tag = tag
    def name(self) -> String:
        return self._tag


struct ReportService(Injectable):
    var db: Inject[Database, PrimaryKey]

    def __init__(out self):
        self.db = Inject[Database, PrimaryKey]()

    def summary(self) -> String:
        return self.db.value().name()


# Keyed value-provider target.
struct Timeout(Copyable):
    var ms: Int
    def __init__(out self, ms: Int):
        self.ms = ms


def make_fast_db() raises -> Database:
    return Database("factory-fast")


def main() raises:
    # --- the default key is DefaultKey and is_default_key answers both ways
    assert_equal(
        True, is_default_key[DefaultKey](), "DefaultKey is the default key"
    )
    assert_equal(
        False, is_default_key[PrimaryKey](), "marker keys are not the default key"
    )

    # --- qualified_name renders the pair
    assert_equal(
        String("'Database' (key: 'PrimaryKey')"),
        qualified_name[Database, PrimaryKey](),
    )

    # --- multiple implementations coexist and resolve deterministically
    comptime keyed_reg = (
        Registry()
        .register_keyed[Database, PrimaryKey]()
        .register_keyed[Database, AnalyticsKey]()
    )
    var app = Container[type_of(keyed_reg)]()

    var primary = app.resolve[Keyed[Database, PrimaryKey]]()
    assert_equal(String("primary"), primary.value().name())

    # --- unkeyed resolution of a keyed-only abstraction does not match:
    # `Inject[Database]` would fail compile-time validation (see
    # tests/compile_fail/cf_unkeyed_with_keyed_only.mojo), so this test
    # observes the registry query instead.
    comptime unkeyed_registered = (
        Registry()
        .register_keyed[Database, PrimaryKey]()
        .keyed_names_for[Database]()
    )
    assert_equal(
        String("'Database' (key: 'PrimaryKey')"),
        String(unkeyed_registered),
    )

    # --- keyed value providers: set_value[Keyed[T, K]] + resolve
    comptime value_reg = (
        Registry()
        .register_keyed_value[Timeout, PrimaryKey]()
        .register_keyed_value[Timeout, AnalyticsKey]()
    )
    var vapp = Container[type_of(value_reg)]()
    vapp.set_value[Keyed[Timeout, PrimaryKey]](Keyed[Timeout, PrimaryKey](Timeout(100)))
    vapp.set_value[Keyed[Timeout, AnalyticsKey]](Keyed[Timeout, AnalyticsKey](Timeout(5000)))
    var fast = vapp.resolve[Keyed[Timeout, PrimaryKey]]()
    var slow = vapp.resolve[Keyed[Timeout, AnalyticsKey]]()
    assert_equal(100, fast.value().ms)
    assert_equal(5000, slow.value().ms)

    # --- keyed factory providers
    comptime factory_reg = (
        Registry()
        .register_keyed_factory[Database, AnalyticsKey, make_fast_db]()
    )
    var fapp = Container[type_of(factory_reg)]()
    var made = fapp.resolve[Keyed[Database, AnalyticsKey]]()
    assert_equal(String("factory-fast"), made.value().name())

    # --- keyed singletons: one canonical per (service, key)
    comptime singleton_reg = (
        Registry()
        .register_keyed[Database, PrimaryKey, provider_scope.singleton]()
        .register_keyed[Database, AnalyticsKey, provider_scope.singleton]()
    )
    var sapp = Container[type_of(singleton_reg)]()
    var s1 = sapp.resolve[Keyed[Database, PrimaryKey]]()
    var s2 = sapp.resolve[Keyed[Database, PrimaryKey]]()
    assert_equal(s1.value().name(), s2.value().name())
    sapp.close()

    # --- qualified inject through a consumer: the graph-validated path
    comptime consumer_reg = (
        Registry()
        .register_keyed[Database, PrimaryKey]()
        .register_keyed[Database, AnalyticsKey]()
        .register[ReportService]()
    )
    var capp = Container[type_of(consumer_reg)]()
    var report = capp.resolve[ReportService]()
    assert_equal(String("primary"), report.summary())
    capp.close()

    # --- keyed lifetime queries answer through the chain
    comptime analytics_is_singleton = is_singleton_scope[
        (
            Registry()
            .register_keyed[Database, AnalyticsKey, provider_scope.singleton]()
            .scope_of[Keyed[Database, AnalyticsKey]]()
        )
    ]()
    assert_equal(True, analytics_is_singleton, "keyed singleton scope query")

    # --- a plain registration and a keyed registration of the same type
    # coexist (different keys)
    comptime mixed_provided = (
        Registry()
        .register[Database]()
        .register_keyed[Database, AnalyticsKey]()
        .provides[Database]()
    )
    assert_equal(True, mixed_provided, "unkeyed registration still provided alongside keyed")

    print("PASS test_keyed")
