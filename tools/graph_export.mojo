# ===----------------------------------------------------------------------=== #
# mjdi graph export runner (P1-01): prints the dependency-graph export of
# showcase registries so tooling can consume real mjdi output.
# ===----------------------------------------------------------------------=== #
# Usage (from the project root):
#
#     mojo run -I . tools/graph_export.mojo showcase json
#     mojo run -I . tools/graph_export.mojo showcase dot
#     mojo run -I . tools/graph_export.mojo before json
#     mojo run -I . tools/graph_export.mojo after json
#
# - `showcase` — a mixed-provider registry (value, factory, class with
#   every lifetime, alias): the graph-viewer fixture.
# - `before` / `after` — two snapshots of one application's registry with
#   intentional architectural drift between them (added and removed
#   services, lifetime changes, provider-kind changes, alias target
#   changes, a Copyable requirement increase): the graph-diff fixtures.
#
# The output is the deterministic `mjdi.graph/1` JSON (or DOT) produced by
# `graph_json` / `graph_dot` — the same export your application emits for
# its own registries. `scripts/export_graph_fixtures.sh` regenerates the
# checked-in fixtures from this tool; CI verifies they are current.
#

from std.sys import argv

from mjdi import (
    Container,
    Inject,
    Injectable,
    Registry,
    graph_dot,
    graph_json,
)
from mjdi.provider import provider_scope


# --- the showcase registry (every provider kind and lifetime) ---

struct ShowcaseConfig(Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct Gateway(Injectable, Copyable):
    var config: Inject[ShowcaseConfig]
    def __init__(out self):
        self.config = Inject[ShowcaseConfig]()
    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()


struct Session(Injectable, Copyable):
    var gateway: Inject[Gateway]
    def __init__(out self):
        self.gateway = Inject[Gateway]()
    def __init__(out self, *, copy: Self):
        self.gateway = copy.gateway.cloned()


struct Worker(Injectable):
    var gateway: Inject[Gateway]
    var session: Inject[Session]
    def __init__(out self):
        self.gateway = Inject[Gateway]()
        self.session = Inject[Session]()


struct Cached(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct Metrics(Copyable):
    var n: Int
    def __init__(out self, var n: Int):
        self.n = n
    def __init__(out self, *, copy: Self):
        self.n = copy.n


def make_metrics() raises -> Metrics:
    return Metrics(1)


struct ReadModel(Injectable, Copyable):
    var config: Inject[ShowcaseConfig]
    def __init__(out self):
        self.config = Inject[ShowcaseConfig]()
    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()


comptime showcase_registry = (
    Registry()
    .register_value[ShowcaseConfig]()
    .register[Gateway, provider_scope.singleton]()
    .register[Session, provider_scope.scoped]()
    .register[Worker]()
    .register[Cached, provider_scope.singleton]()
    .register_factory[Metrics, make_metrics, provider_scope.singleton]()
    .register_alias[ReadModel, Cached]()
)


# --- the "before" snapshot of the evolving application ---

struct V1Config(Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct V1Repo(Injectable, Copyable):
    var config: Inject[V1Config]
    def __init__(out self):
        self.config = Inject[V1Config]()
    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()


struct V1Service(Injectable):
    var repo: Inject[V1Repo]
    def __init__(out self):
        self.repo = Inject[V1Repo]()


struct V1Legacy(Injectable):
    def __init__(out self):
        pass


comptime before_registry = (
    Registry()
    .register_value[V1Config]()
    .register[V1Repo]()
    .register[V1Service]()
    .register[V1Legacy]()
)


# --- the "after" snapshot: intentional architectural drift ---
# - V1Repo lifetime: transient -> singleton (a Copyable requirement increase)
# - V1Legacy removed
# - V2Cache added (factory)
# - V1Service gains a V2Cache dependency

struct V2Cache(Copyable):
    var hits: Int
    def __init__(out self, var hits: Int):
        self.hits = hits
    def __init__(out self, *, copy: Self):
        self.hits = copy.hits


def make_v2_cache() raises -> V2Cache:
    return V2Cache(0)


struct V1ServiceAfter(Injectable):
    var repo: Inject[V1Repo]
    var cache: Inject[V2Cache]
    def __init__(out self):
        self.repo = Inject[V1Repo]()
        self.cache = Inject[V2Cache]()


comptime after_registry = (
    Registry()
    .register_value[V1Config]()
    .register[V1Repo, provider_scope.singleton]()
    .register_factory[V2Cache, make_v2_cache, provider_scope.singleton]()
    .register[V1ServiceAfter]()
)





def main() raises:
    var args = argv()
    var which = String("showcase")
    var fmt = String("json")
    if len(args) > 1:
        which = String(args[1])
    if len(args) > 2:
        fmt = String(args[2])

    comptime showcase = type_of(showcase_registry)
    comptime before = type_of(before_registry)
    comptime after = type_of(after_registry)

    if which == "showcase":
        if fmt == "dot":
            print(graph_dot[showcase]())
        else:
            print(graph_json[showcase]())
    elif which == "before":
        print(graph_json[before]())
    elif which == "after":
        print(graph_json[after]())
    else:
        raise Error(
            "usage: mojo run -I . tools/graph_export.mojo <showcase|before|after> <json|dot>"
        )
