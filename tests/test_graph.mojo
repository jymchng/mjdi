# Tests for the dependency-graph introspection API (P1-01 / P1-04):
# `graph_json` (deterministic, versioned JSON export), `graph_dot`
# (Graphviz DOT export), `explain_resolution` (human-readable explanation),
# and the invalid-graph marking that makes the export useful before the
# composition root compiles a Container.
from std.testing import assert_equal, assert_true

from mjdi import (
    Container,
    Inject,
    Injectable,
    Registry,
    explain_resolution,
    graph_dot,
    graph_json,
    registry_summary,
)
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


struct Session(Injectable, Copyable):
    var repo: Inject[Repo]
    def __init__(out self):
        self.repo = Inject[Repo]()
    def __init__(out self, *, copy: Self):
        self.repo = copy.repo.cloned()


struct CacheSvc(Injectable):
    def __init__(out self):
        pass


struct Wrapped(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()


struct ThirdParty(Copyable):
    var n: Int
    def __init__(out self, var n: Int):
        self.n = n
    def __init__(out self, *, copy: Self):
        self.n = copy.n


def make_tp() raises -> ThirdParty:
    return ThirdParty(3)


comptime showcase_reg = (
    Registry()
    .use_value[Cfg]()
    .register[Repo, provider_scope.singleton]()
    .register[Session, provider_scope.scoped]()
    .register[CacheSvc]()
    .register_alias[Wrapped, Repo]()
    .use_provider[ThirdParty, make_tp, provider_scope.singleton]()
)


# --- the invalid-graph fixtures: a service with an unregistered dependency
# --- (no Container is constructed for this registry below, so the graph
# --- exports instead of failing compilation) ---
struct Unregistered(Injectable):
    def __init__(out self):
        pass


struct MissingDep(Injectable):
    var dep: Inject[Unregistered]
    def __init__(out self):
        self.dep = Inject[Unregistered]()


comptime invalid_reg = Registry().register[MissingDep]()



def main() raises:
    # --- A. JSON export: schema, deterministic node order, full node
    # --- metadata (registration source included), and edge data ---
    var js = graph_json[type_of(showcase_reg)]()

    assert_true(js.find("\"schema\": \"mjdi.graph/1\"") >= 0, "versioned schema is exported")
    assert_true(js.find("\"nodes\": [{\"service\":\"Cfg\"") >= 0, "registration order: value provider first")
    assert_true(
        js.find(
            "{\"service\":\"Cfg\",\"provider\":\"value\",\"registration\":\"use_value[T]\",\"lifetime\":\"transient\""
        )
        >= 0,
        "value node carries kind, registration source, and lifetime",
    )
    assert_true(
        js.find(
            "{\"service\":\"Repo\",\"provider\":\"class\",\"registration\":\"register[T]\",\"lifetime\":\"singleton\""
        )
        >= 0,
        "class node carries its registration source and lifetime",
    )
    assert_true(
        js.find(
            "\"service\":\"Session\",\"provider\":\"class\",\"registration\":\"register[T]\",\"lifetime\":\"scoped\",\"alias\":false,\"alias_target\":null,\"linear\":false,\"copyable\":true,\"scope_required\":true"
        )
        >= 0,
        "scoped node reports scope_required",
    )
    assert_true(
        js.find(
            "{\"service\":\"Wrapped\",\"provider\":\"alias\",\"registration\":\"register_alias[From, To]\",\"lifetime\":\"singleton\",\"alias\":true,\"alias_target\":\"Repo\""
        )
        >= 0,
        "alias node reports the target and the effective (inherited) lifetime",
    )
    assert_true(
        js.find(
            "{\"service\":\"ThirdParty\",\"provider\":\"factory\",\"registration\":\"use_provider[T, factory]\",\"lifetime\":\"singleton\""
        )
        >= 0,
        "factory node carries its registration source",
    )
    assert_true(
        js.find("{\"consumer\":\"Repo\",\"dependency\":\"Cfg\",\"relation\":\"inject\",\"lifetime\":\"transient\",\"provider\":\"value\",\"provided\":true}")
        >= 0,
        "inject edge carries dependency kind, lifetime, and provided status",
    )
    assert_true(
        js.find("{\"consumer\":\"Wrapped\",\"dependency\":\"Repo\",\"relation\":\"alias\",\"lifetime\":\"singleton\",\"provided\":true}")
        >= 0,
        "alias relation is exported as its own edge kind",
    )
    assert_true(
        js.find("{\"consumer\":\"Session\",\"dependency\":\"Repo\",\"relation\":\"inject\",\"lifetime\":\"singleton\"")
        >= 0,
        "dependency lifetimes are the effective (registered) lifetimes",
    )
    # Determinism: the same registry type exports byte-for-byte identically.
    assert_equal(graph_json[type_of(showcase_reg)](), js, "export is deterministic per registry type")
    assert_equal(registry_summary[type_of(showcase_reg)](), "providers: 6", "registry summary counts providers")

    # --- B. DOT export ---
    var dot = graph_dot[type_of(showcase_reg)]()
    assert_true(dot.find("digraph mjdi {") >= 0, "DOT digraph header")
    assert_true(dot.find("\"Cfg\" [label=\"{Cfg|value|transient}\"") >= 0, "value node statement with kind and lifetime")
    assert_true(dot.find("\"Repo\" [label=\"{Repo|class|singleton}\"") >= 0, "class node statement")
    assert_true(dot.find("\"Wrapped\" [label=\"{Wrapped|alias|singleton}\"") >= 0, "alias node statement")
    assert_true(dot.find("\"Wrapped\" -> \"Repo\" [style=dashed];") >= 0, "alias edge renders dashed")
    assert_true(dot.find("\"Session\" -> \"Repo\";") >= 0, "inject edge statement")
    assert_equal(graph_dot[type_of(showcase_reg)](), dot, "DOT export is deterministic")

    # --- C. explain_resolution: the facts mirror resolution behavior ---
    var repo_explain = explain_resolution[type_of(showcase_reg), Repo]()
    assert_true(repo_explain.find("Service: Repo") >= 0, "explain names the service")
    assert_true(repo_explain.find("Provider: class (ClassProvider)") >= 0, "explain names the provider kind and descriptor")
    assert_true(repo_explain.find("Registration: register[T]") >= 0, "explain names the registration source")
    assert_true(repo_explain.find("Effective lifetime: singleton") >= 0, "explain reports the effective lifetime")
    assert_true(repo_explain.find("  Cfg — value, transient, provided") >= 0, "explain lists dependencies with kind and lifetime")
    assert_true(
        repo_explain.find("Cache owner: the resolving context — the Container, or the Scope it was resolved through") >= 0,
        "explain reports cache ownership for singletons (scope-aware)",
    )
    assert_true(repo_explain.find("Scope required: no") >= 0, "explain reports scope requirement")
    assert_true(
        repo_explain.find("Copyable requirement: yes — consumers receive copies of the cached canonical instance") >= 0,
        "explain reports the copyability requirement",
    )

    var session_explain = explain_resolution[type_of(showcase_reg), Session]()
    assert_true(session_explain.find("Effective lifetime: scoped") >= 0, "scoped lifetime explained")
    assert_true(
        session_explain.find(
            "Scope required: yes — resolving directly from the container is rejected at runtime"
        )
        >= 0,
        "why a scope is required is explained",
    )
    assert_true(session_explain.find("Cache owner: the owning Scope") >= 0, "cache owner for scoped services")

    var wrapped_explain = explain_resolution[type_of(showcase_reg), Wrapped]()
    assert_true(wrapped_explain.find("Alias binding: bound to Repo") >= 0, "alias binding explained")
    assert_true(wrapped_explain.find("Effective lifetime: singleton") >= 0, "alias inherits target lifetime")

    var value_explain = explain_resolution[type_of(showcase_reg), Cfg]()
    assert_true(value_explain.find("Provider: value (ValueProvider)") >= 0, "value provider explained")
    assert_true(value_explain.find("the runtime value slot (container.set_value[T](value))") >= 0, "value construction path")

    var factory_explain = explain_resolution[type_of(showcase_reg), ThirdParty]()
    assert_true(
        factory_explain.find("the registered factory function runs once per resolution (transient) or once per owning context") >= 0,
        "factory construction path",
    )

    # --- D. explain for an unregistered type fails compilation (compile-fail
    # --- fixture cf_explain_unregistered); here: the explanation for a
    # --- service resolved through an OVERRIDE reports the override ---
    comptime overridden = (
        Registry()
        .use_value[Cfg]()
        .register[Repo]()
        .override[Repo, provider_scope.singleton]()
    )
    var oexplain = explain_resolution[type_of(overridden), Repo]()
    assert_true(oexplain.find("Registration: override[T]") >= 0, "override registration source is explained")
    assert_true(oexplain.find("Effective lifetime: singleton") >= 0, "override lifetime change is explained")

    # --- E. invalid graphs export with problems marked (they do NOT fail
    # --- compilation here because no Container is constructed) ---
    var invalid_js = graph_json[type_of(invalid_reg)]()
    assert_true(
        invalid_js.find("\"service\":\"MissingDep\"") >= 0 and invalid_js.find("\"valid\":false") >= 0,
        "the node with a missing dependency is marked invalid",
    )
    assert_true(
        invalid_js.find("missing dependency: Unregistered") >= 0,
        "the missing dependency is named in the problems list",
    )
    assert_true(
        invalid_js.find("\"provided\":false") >= 0,
        "the edge to the missing dependency is marked not-provided",
    )
    var invalid_explain = explain_resolution[type_of(invalid_reg), MissingDep]()
    assert_true(
        invalid_explain.find("Unregistered — class, transient, MISSING PROVIDER") >= 0,
        "explanations flag missing providers",
    )
    var invalid_dot = graph_dot[type_of(invalid_reg)]()
    assert_true(
        invalid_dot.find("color=\"#b85450\"") >= 0,
        "invalid nodes get the red border in DOT",
    )

    print("PASS test_graph")
