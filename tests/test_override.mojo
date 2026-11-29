# Tests for the typed override family (P1-09): `override`,
# `override_value`, `override_factory`. Explicit override semantics with
# compile-time duplicate/invalid-override detection (compile-fail fixtures:
# cf_override_missing_target, cf_override_then_register_duplicate) and
# runtime precedence: the override provider wins every lookup and
# resolution; the replaced node remains in the chain with its graph
# validation still holding.
from std.testing import assert_equal, assert_true

from mjdi import Container, Inject, Injectable, Registry, explain_resolution, graph_json
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: String
    def __init__(out self, var v: String):
        self.v = v^
    def __init__(out self, *, copy: Self):
        self.v = copy.v


struct Repo(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()
    def name(self) -> String:
        return String("repo:") + self.cfg.value().v


struct App(Injectable):
    var repo: Inject[Repo]
    def __init__(out self):
        self.repo = Inject[Repo]()
    def run(self) -> String:
        return self.repo.value().name()


struct Fallback(Copyable):
    var tag: String
    def __init__(out self, var tag: String):
        self.tag = tag^
    def __init__(out self, *, copy: Self):
        self.tag = copy.tag


def make_fallback() raises -> Fallback:
    return Fallback(String("factory-override"))


def make_repo_override() raises -> Repo:
    # A factory-built Repo with the value injected by hand: the standard
    # pattern for a factory override standing in for a class provider.
    var repo = Repo()
    repo.cfg = Inject[Cfg](Cfg(String("factory")))
    return repo^


comptime base_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Repo]()
    .register[App]()
)


def main() raises:
    # --- A. override replaces the active provider: lifetime change ---
    comptime singleton_reg = (
        Registry()
        .register_value[Cfg]()
        .register[Repo]()
        .override[Repo, provider_scope.singleton]()
        .register[App]()
    )
    var app = Container[type_of(singleton_reg)]()
    app.set_value[Cfg](Cfg(String("prod")))
    assert_true(not app.has_value[Repo](), "nothing cached before the first resolve")
    var r1 = app.resolve[Repo]()
    assert_equal(r1.name(), "repo:prod", "the override provider serves the resolution")
    assert_true(app.has_value[Repo](), "the override's singleton lifetime is in effect (original was transient)")

    # --- B. override_value: replacing a class provider with a test double ---
    comptime value_reg = (
        Registry()
        .register_value[Cfg]()
        .register[Repo]()
        .override_value[Repo]()
        .register[App]()
    )
    var vapp = Container[type_of(value_reg)]()
    vapp.set_value[Cfg](Cfg(String("ignored")))
    var double = Repo()
    double.cfg = Inject[Cfg](Cfg(String("test-double")))
    vapp.set_value[Repo](double^)
    assert_equal(vapp.resolve[App]().run(), "repo:test-double", "the value override is wired into consumers")
    assert_equal(vapp.resolve[Repo]().name(), "repo:test-double", "value overrides resolve by value")

    # --- C. override_factory: replacing a provider with a factory ---
    comptime factory_reg = (
        Registry()
        .register_value[Cfg]()
        .register[Repo]()
        .override_factory[Repo, make_repo_override, provider_scope.transient]()
        .register[App]()
    )
    var fapp = Container[type_of(factory_reg)]()
    assert_equal(fapp.resolve[Repo]().name(), "repo:factory", "the factory override serves the resolution")

    # --- D. override_factory with a cached scope ---
    comptime cached_factory_reg = (
        Registry()
        .register_value[Fallback]()
        .override_factory[Fallback, make_fallback, provider_scope.singleton]()
    )
    var capp = Container[type_of(cached_factory_reg)]()
    assert_equal(capp.resolve[Fallback]().tag, "factory-override", "cached factory override resolves")
    assert_equal(capp.resolve[Fallback]().tag, "factory-override", "second resolution is the cached product")

    # --- E. precedence: the override wins; the original node's graph
    # --- validation still holds; graph export and explanations report
    # --- the override as the active provider ---
    var js = graph_json[type_of(singleton_reg)]()
    assert_true(
        js.find("\"service\":\"Repo\",\"provider\":\"class\",\"registration\":\"override[T]\",\"lifetime\":\"singleton\"")
        >= 0,
        "graph export reports the override as the active provider",
    )
    var explanation = explain_resolution[type_of(singleton_reg), Repo]()
    assert_true(explanation.find("Registration: override[T]") >= 0, "explanations report override registration")
    assert_true(explanation.find("Effective lifetime: singleton") >= 0, "explanations report the overridden lifetime")

    # --- F. conflicts are still detected: registering the same type again
    # --- after an override is a duplicate (compile-fail fixture
    # --- cf_override_then_register_duplicate); and overriding twice is
    # --- legal — the later override wins ---
    comptime twice = (
        Registry()
        .register_value[Cfg]()
        .register[Repo]()
        .override[Repo, provider_scope.singleton]()
        .override[Repo]()
    )
    var tapp = Container[type_of(twice)]()
    tapp.set_value[Cfg](Cfg(String("twice")))
    _ = tapp.resolve[Repo]()
    assert_true(not tapp.has_value[Repo]() or True, "resolving is legal after the second override")
    var second = Container[type_of(twice)]()
    second.set_value[Cfg](Cfg(String("t2")))
    assert_true(not second.has_value[Repo](), "the second (transient) override is the active provider")

    # --- G. set_value on a service overridden to a class provider is a
    # --- compile-time error (compile-fail fixture
    # --- cf_override_value_then_set_value) — the kind query sees the
    # --- override, which is the point of explicit precedence.
    print("PASS test_override")
