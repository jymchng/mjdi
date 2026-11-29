# ===----------------------------------------------------------------------=== #
# mjdi playground export runner (P2-13): prints the dependency-graph export
# and registry composition of the playground preset registries so the
# documentation playground serves real mjdi output.
# ===----------------------------------------------------------------------=== #
# Usage (from the project root):
#
#     mojo run -I . tools/playground_export.mojo <preset> <json|dot>
#
# Presets mirror the example applications they are named after:
#
# - `basic_wiring`     — examples/basic_wiring (two class providers, one
#   Inject edge: the smallest complete wiring).
# - `keyed_providers`  — examples/keyed_providers (two keyed class
#   providers of one service type under two key types, plus their
#   consumers).
# - `scope_hierarchy`  — examples/scope_hierarchy (a scoped and a
#   singleton provider; the scope topology is runtime, the graph shows
#   the registrations).
# - `assisted_reports` — examples/assisted_reports (an assisted factory
#   whose runtime parameter the caller supplies, plus its class
#   dependencies).
#
# The struct definitions are the same shapes as the examples' (same
# `Inject`/`Assisted` fields, same provider kinds and lifetimes) so the
# exported graph is the graph those examples actually resolve through.
# The output is the deterministic `mjdi.graph/1` JSON (or DOT) produced by
# `graph_json` / `graph_dot`. `scripts/export_playground_artifacts.py`
# regenerates the playground artifacts from this tool at release time.
#

from std.sys import argv

from mjdi import (
    Assisted,
    Container,
    Inject,
    Injectable,
    Registry,
    graph_dot,
    graph_json,
)
from mjdi.provider import provider_scope


# --- basic_wiring: the smallest complete wiring ---

struct MessageRenderer(Injectable, Copyable):
    def render(self, name: String) -> String:
        return String("Hello, ") + name + String("!")
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct GreetingService(Injectable, Copyable):
    var renderer: Inject[MessageRenderer]
    def __init__(out self):
        self.renderer = Inject[MessageRenderer]()
    def __init__(out self, *, copy: Self):
        self.renderer = copy.renderer.cloned()


comptime basic_wiring_registry = (
    Registry()
    .register[MessageRenderer]()
    .register[GreetingService]()
)


# --- keyed_providers: one service type, two compile-time keys ---

struct PrimaryKey:
    pass


struct AnalyticsKey:
    pass


struct Database(Injectable, Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url


def make_primary() raises -> Database:
    return Database("primary")


def make_analytics() raises -> Database:
    return Database("analytics")


struct OrderService(Injectable):
    var db: Inject[Database, PrimaryKey]

    def __init__(out self):
        self.db = Inject[Database, PrimaryKey]()


struct AnalyticsService(Injectable):
    var db: Inject[Database, AnalyticsKey]

    def __init__(out self):
        self.db = Inject[Database, AnalyticsKey]()


comptime keyed_registry = (
    Registry()
    .register_keyed_factory[Database, PrimaryKey, make_primary]()
    .register_keyed_factory[Database, AnalyticsKey, make_analytics]()
    .register[OrderService]()
    .register[AnalyticsService]()
)


# --- scope_hierarchy: scoped + singleton ---

struct Session(Injectable, Copyable):
    var label: String
    def __init__(out self):
        self.label = String("session")
    def __init__(out self, *, copy: Self):
        self.label = copy.label


struct Cache(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


comptime scope_hierarchy_registry = (
    Registry()
    .register[Session, provider_scope.scoped]()
    .register[Cache, provider_scope.singleton]()
)


# --- assisted_reports: caller supplies one runtime parameter ---

struct ConnParam(Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct ReportRepository(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct DailyReport(Injectable):
    var repo: Inject[ReportRepository]
    var clock: Inject[Clock]
    var connection: Assisted[ConnParam]

    def __init__(out self, cfg: ConnParam):
        self.repo = Inject[ReportRepository]()
        self.clock = Inject[Clock]()
        self.connection = Assisted[ConnParam](cfg.copy())


def make_daily(cfg: ConnParam) raises -> DailyReport:
    return DailyReport(cfg.copy())


comptime assisted_registry = (
    Registry()
    .register[ReportRepository]()
    .register[Clock]()
    .register_assisted[DailyReport, ConnParam, make_daily]()
)


def main() raises:
    var args = argv()
    var which = String("basic_wiring")
    var fmt = String("json")
    if len(args) > 1:
        which = String(args[1])
    if len(args) > 2:
        fmt = String(args[2])

    comptime basic = type_of(basic_wiring_registry)
    comptime keyed = type_of(keyed_registry)
    comptime scopes = type_of(scope_hierarchy_registry)
    comptime assisted = type_of(assisted_registry)

    # runtime fmt: compare per branch (comptime bindings cannot take
    # dynamic values)

    if which == "basic_wiring":
        if fmt == "dot":
            print(graph_dot[basic]())
        else:
            print(graph_json[basic]())
    elif which == "keyed_providers":
        if fmt == "dot":
            print(graph_dot[keyed]())
        else:
            print(graph_json[keyed]())
    elif which == "scope_hierarchy":
        if fmt == "dot":
            print(graph_dot[scopes]())
        else:
            print(graph_json[scopes]())
    elif which == "assisted_reports":
        if fmt == "dot":
            print(graph_dot[assisted]())
        else:
            print(graph_json[assisted]())
    else:
        raise Error(
            "usage: mojo run -I . tools/playground_export.mojo "
            "<basic_wiring|keyed_providers|scope_hierarchy|assisted_reports> <json|dot>"
        )
