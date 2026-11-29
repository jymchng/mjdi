# Tests for the InjectableLifecycle trait: post_construct runs on the fully
# wired instance at every construction mjdi performs, and pre_destruct runs
# when mjdi releases a cached canonical instance through Container.close() /
# Scope.close_scope(). The pre_destruct invocations print
# "pre-destruct: <label>" markers; run_tests.sh verifies the exact marker
# count (5) for this file in addition to the usual PASS check.
from std.testing import assert_equal

from mjdi import (
    Container,
    Injectable,
    InjectableLifecycle,
    Inject,
    Registry,
)
from mjdi.provider import provider_scope


struct AppConfig(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


# --- transient service: post_construct on every resolution; pre_destruct
# --- never fires (transient instances are owned by the caller) ---
struct WiredService(Injectable, InjectableLifecycle):
    var config: Inject[AppConfig]
    var stamp: String

    def __init__(out self):
        self.config = Inject[AppConfig]()
        self.stamp = "unset"

    def post_construct(mut self) raises:
        # Reading the marker proves the hook runs AFTER the wiring phase:
        # reading an unresolved marker aborts the program.
        self.stamp = String("wired:") + self.config.value().label

    def pre_destruct(mut self):
        # mjdi never releases transient instances; this must never print.
        print("pre-destruct: wired-service")


# --- cached service: post_construct once per canonical construction;
# --- pre_destruct at close()/close_scope() before the slot drops it ---
struct CachedService(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[AppConfig]
    var initialized: Bool

    def __init__(out self):
        self.config = Inject[AppConfig]()
        self.initialized = False

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.initialized = copy.initialized

    def post_construct(mut self) raises:
        self.initialized = True

    def pre_destruct(mut self):
        print("pre-destruct:", self.config.value().label)

    def stamp(self) -> String:
        return String("wired:") + self.config.value().label


# --- alias source: constructed through the Injectable contract like any
# --- class provider and cached in the alias slot, so both hooks apply ---
struct DbRepo(Injectable):
    def __init__(out self):
        pass


struct AliasedRepo(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[AppConfig]
    var stamp: String

    def __init__(out self):
        self.config = Inject[AppConfig]()
        self.stamp = "unset"

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.stamp = copy.stamp

    def post_construct(mut self) raises:
        self.stamp = String("wired:") + self.config.value().label

    def pre_destruct(mut self):
        print("pre-destruct:", self.config.value().label)


# --- cached factory product: the factory owns construction (so
# --- post_construct is NOT called), but mjdi owns the release (so
# --- pre_destruct fires when the cached product is dropped) ---
struct FactoryProduct(Copyable, InjectableLifecycle):
    var stamp: String

    def __init__(out self, var stamp: String):
        self.stamp = stamp^

    def __init__(out self, *, copy: Self):
        self.stamp = copy.stamp

    def post_construct(mut self) raises:
        # Would overwrite the factory's stamp if mjdi wrongly invoked it.
        self.stamp = String("post-construct-ran")

    def pre_destruct(mut self):
        print("pre-destruct: factory-product")


def make_product() raises -> FactoryProduct:
    var p = FactoryProduct(String("factory"))
    return p^


def main() raises:
    # --- A. transient: post_construct runs on every construction, after
    # --- the wiring phase; pre_destruct never fires for transients ---
    comptime treg = (
        Registry()
        .register_value[AppConfig]()
        .register[WiredService]()
    )
    var tapp = Container[type_of(treg)]()
    tapp.set_value[AppConfig](AppConfig("app-one"))
    var first = tapp.resolve[WiredService]()
    assert_equal(first.stamp, "wired:app-one", "post_construct ran after the wiring phase (transient)")
    assert_equal(first.config.is_resolved(), True, "the dependency was resolved before the hook ran")
    tapp.set_value[AppConfig](AppConfig("app-two"))
    assert_equal(
        tapp.resolve[WiredService]().stamp,
        "wired:app-two",
        "transient re-constructs and re-runs post_construct",
    )

    # --- B. singleton: post_construct once per canonical construction;
    # --- close() releases the canonical instance with pre_destruct ---
    comptime sreg = (
        Registry()
        .register_value[AppConfig]()
        .register[CachedService, provider_scope.singleton]()
    )
    var sapp = Container[type_of(sreg)]()
    sapp.set_value[AppConfig](AppConfig("db-one"))
    var r1 = sapp.resolve[CachedService]()
    assert_equal(r1.initialized, True, "post_construct ran for the singleton canonical instance")
    sapp.set_value[AppConfig](AppConfig("db-ignored"))
    assert_equal(
        sapp.resolve[CachedService]().stamp(),
        "wired:db-one",
        "singleton was constructed exactly once (consumers receive copies)",
    )
    # marker: "pre-destruct: db-one"
    sapp.close()
    sapp.set_value[AppConfig](AppConfig("db-three"))
    assert_equal(
        sapp.resolve[CachedService]().stamp(),
        "wired:db-three",
        "close() released the canonical instance; the next resolve re-constructs",
    )

    # --- C. scoped: post_construct once per scope's canonical instance;
    # --- close_scope() releases it with pre_destruct ---
    comptime creg = (
        Registry()
        .register_value[AppConfig]()
        .register[CachedService, provider_scope.scoped]()
    )
    var capp = Container[type_of(creg)]()
    capp.set_value[AppConfig](AppConfig("req-1"))
    var scope1 = capp.create_scope()
    assert_equal(
        scope1.resolve[CachedService]().initialized,
        True,
        "post_construct ran for the scoped canonical instance",
    )
    # marker: "pre-destruct: req-1"
    scope1.close_scope()
    scope1.set_value[AppConfig](AppConfig("req-2"))
    assert_equal(
        scope1.resolve[CachedService]().stamp(),
        "wired:req-2",
        "close_scope() released the scoped instance; the next resolve re-constructs",
    )

    # --- D. a singleton resolved through a scope is cached IN the scope
    # --- (documented lifetime semantics), so close_scope() releases it
    # --- with the hook too ---
    comptime dreg = (
        Registry()
        .register_value[AppConfig]()
        .register[CachedService, provider_scope.singleton]()
    )
    var dapp = Container[type_of(dreg)]()
    dapp.set_value[AppConfig](AppConfig("scope-svc"))
    var scope2 = dapp.create_scope()
    assert_equal(
        scope2.resolve[CachedService]().stamp(),
        "wired:scope-svc",
        "a singleton resolved through the scope caches in the scope",
    )
    # marker: "pre-destruct: scope-svc"
    scope2.close_scope()

    # --- E. alias: the alias source is constructed through the
    # --- Injectable contract and cached in the alias slot (singleton-
    # --- scoped target), so both hooks apply ---
    comptime areg = (
        Registry()
        .register_value[AppConfig]()
        .register[DbRepo, provider_scope.singleton]()
        .register_alias[AliasedRepo, DbRepo]()
    )
    var aapp = Container[type_of(areg)]()
    aapp.set_value[AppConfig](AppConfig("alias-one"))
    assert_equal(
        aapp.resolve[AliasedRepo]().stamp,
        "wired:alias-one",
        "post_construct ran through the alias construction path",
    )
    # marker: "pre-destruct: alias-one"
    aapp.close()
    aapp.set_value[AppConfig](AppConfig("alias-two"))
    assert_equal(
        aapp.resolve[AliasedRepo]().stamp,
        "wired:alias-two",
        "close() released the cached alias instance; it re-constructs",
    )

    # --- F. cached factory product: the factory owns construction (no
    # --- post_construct), but mjdi owns the release (pre_destruct fires)
    comptime freg = (
        Registry()
        .register_factory[FactoryProduct, make_product, provider_scope.singleton]()
    )
    var fapp = Container[type_of(freg)]()
    assert_equal(
        fapp.resolve[FactoryProduct]().stamp,
        "factory",
        "the factory owns construction; post_construct is NOT called for factory products",
    )
    # marker: "pre-destruct: factory-product"
    fapp.close()
    assert_equal(
        fapp.resolve[FactoryProduct]().stamp,
        "factory",
        "close() released the cached factory product; the factory runs again",
    )

    print("PASS test_lifecycle")
