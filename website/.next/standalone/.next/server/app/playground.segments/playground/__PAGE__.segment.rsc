1:"$Sreact.fragment"
2:I[22016,["/_next/static/chunks/310f3d610f60cdd8.js","/_next/static/chunks/e2338b0afb60171a.js","/_next/static/chunks/06ec782829e62aa5.js","/_next/static/chunks/df33091d6ad2729f.js","/_next/static/chunks/aa82d27c0ae86492.js","/_next/static/chunks/07950c5833d10ce1.js"],""]
3:I[17194,["/_next/static/chunks/310f3d610f60cdd8.js","/_next/static/chunks/e2338b0afb60171a.js","/_next/static/chunks/06ec782829e62aa5.js","/_next/static/chunks/df33091d6ad2729f.js","/_next/static/chunks/aa82d27c0ae86492.js","/_next/static/chunks/07950c5833d10ce1.js"],"Playground"]
a:I[97367,["/_next/static/chunks/ff1a16fafef87110.js","/_next/static/chunks/0bd6498bda341889.js"],"OutletBoundary"]
b:"$Sreact.suspense"
4:T641,# ===----------------------------------------------------------------------=== #
# Example 01: basic automatic wiring.
# ===----------------------------------------------------------------------=== #
# The smallest useful mjdi application.
#
# `GreetingService` depends on `MessageRenderer` through an `Inject[T]`
# field. Both are registered as class providers at compile time; the
# container wires the chain automatically when `GreetingService` is
# resolved. Missing providers would be rejected before any application
# code runs (see tests/test_dependency_graph.mojo for the failing case).
#
# Run from the project root:
#
#     mojo run -I . examples/basic_wiring/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry


struct MessageRenderer(Injectable):
    """Formats the greeting text (the innermost service)."""

    def render(self, name: String) -> String:
        return String("Hello, ") + name + String("!")


struct GreetingService(Injectable):
    """The application entry-point service; mjdi injects the renderer."""

    var renderer: Inject[MessageRenderer]

    def greet(self, name: String) -> String:
        return self.renderer.value().render(name)


def run_demo() raises -> String:
    """Builds the registry, resolves the service, returns the report."""
    comptime app_registry = (
        Registry()
        .register[MessageRenderer]()
        .register[GreetingService]()
    )
    var app = Container[type_of(app_registry)]()
    var service = app.resolve[GreetingService]()
    return service.greet("Mojo")


def main() raises:
    print(run_demo())
5:T68f,# Keyed/qualified registrations (P2-01 / P2-02): two implementations of
# one abstraction selected by compile-time keys.

from mjdi import Container, Inject, Injectable, Keyed, Registry


struct PrimaryKey: pass
struct AnalyticsKey: pass


struct Database(Injectable, Copyable):
    var _tag: String

    def __init__(out self):
        self._tag = String("primary")

    def __init__(out self, tag: String):
        self._tag = tag

    def query(self) -> String:
        return self._tag + "-rows"


struct OrderService(Injectable):
    var db: Inject[Database, PrimaryKey]

    def __init__(out self):
        self.db = Inject[Database, PrimaryKey]()

    def place(self) -> String:
        return "order:" + self.db.value().query()


struct AnalyticsService(Injectable):
    var db: Inject[Database, AnalyticsKey]

    def __init__(out self):
        self.db = Inject[Database, AnalyticsKey]()

    def report(self) -> String:
        return "stats:" + self.db.value().query()


def make_primary() raises -> Database:
    return Database("primary")


def make_analytics() raises -> Database:
    return Database("analytics")


comptime app_registry = (
    Registry()
    .register_keyed_factory[Database, PrimaryKey, make_primary]()
    .register_keyed_factory[Database, AnalyticsKey, make_analytics]()
    .register[OrderService]()
    .register[AnalyticsService]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()
    var orders = app.resolve[OrderService]()
    var stats = app.resolve[AnalyticsService]()
    var out = orders.place() + " | " + stats.report()
    app.close()
    return out


def main() raises:
    print(run_demo())
6:T69c,# Named and child scopes (P2-10): scope naming, copy-inheritance, and
# independent release.

from mjdi import Container, Injectable, Registry
from mjdi.provider import provider_scope


struct Session(Injectable, Copyable):
    var _label: String

    def __init__(out self):
        self._label = String("session")

    def __init__(out self, label: String):
        self._label = label

    def label(self) -> String:
        return self._label


struct Cache(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return "cache"


comptime app_registry = (
    Registry()
    .register[Session, provider_scope.scoped]()
    .register[Cache, provider_scope.singleton]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()

    var request = app.create_scope("request-42")
    var scope_line = "scope:" + request.scope_name()

    var session = request.resolve[Session]()
    var session_line = "session:" + session.label()

    # A child scope inherits copies of what the parent resolved and
    # owns every copy outright: closing the parent never touches it.
    var child = request.child_scope()
    var child_session = child.resolve[Session]()
    var child_line = "child session:" + child_session.label()

    request.close_scope()
    var after_parent_close = child.resolve[Cache]()
    var after_line = "child resolves after parent close: " + after_parent_close.name()
    child.close_scope()

    app.close()
    return (
        scope_line
        + "\n"
        + session_line
        + "\n"
        + child_line
        + "\n"
        + after_line
    )


def main() raises:
    print(run_demo())
7:T6b9,# Assisted injection + registry bundles + conditional providers
# (P2-07 / P2-08 / P2-09): runtime connection strings for report
# services whose other dependencies stay in the registry.

from mjdi import Assisted, Container, Inject, Injectable, Registry
struct ReportRepository(Injectable, Copyable):
    def __init__(out self):
        pass

    def fetch(self) -> String:
        return "rows"


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass

    def now(self) -> String:
        return "t1"


struct ConnParam(Copyable, Movable, Deinitable):
    var url: String

    def __init__(out self, url: String):
        self.url = url


struct DailyReport(Injectable):
    var repo: Inject[ReportRepository]
    var clock: Inject[Clock]
    var connection: Assisted[ConnParam]

    def __init__(out self, cfg: ConnParam):
        self.repo = Inject[ReportRepository]()
        self.clock = Inject[Clock]()
        self.connection = Assisted[ConnParam](cfg.copy())

    def render(self) -> String:
        return (
            self.clock.value().now()
            + ":"
            + self.repo.value().fetch()
            + "@"
            + self.connection.value().url
        )


def make_daily(cfg: ConnParam) raises -> DailyReport:
    return DailyReport(cfg.copy())


comptime app_registry = (
    Registry()
    .register[ReportRepository]()
    .register[Clock]()
    .register_assisted[DailyReport, ConnParam, make_daily]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()
    var report = app.assisted[DailyReport](ConnParam("postgres://prod"))
    var out = report.render()
    app.close()
    return out


def main() raises:
    print(run_demo())
0:{"buildId":"0zB8d6Ges5LPh7Jt6xSim","rsc":["$","$1","c",{"children":[["$","main",null,{"className":"container mx-auto max-w-5xl px-4 py-10","children":[["$","h1",null,{"className":"mb-2 text-3xl font-bold","children":"mjdi playground"}],["$","p",null,{"className":"text-muted-foreground mb-2","children":"Learn mjdi from verified examples: dependency declarations, registry composition, provider and lifetime selection, the exported dependency graph, the exact runtime output, and what the compiler does when the wiring is wrong."}],["$","p",null,{"className":"mb-6 text-sm","children":[["$","$L2",null,{"className":"underline","href":"/docs/0.10.0/tutorial","children":"Follow the tutorial"}]," ","·"," ",["$","$L2",null,{"className":"underline","href":"/docs/0.10.0/getting-started","children":"Getting started"}]," ","·"," ",["$","$L2",null,{"className":"underline","href":"/graph-viewer","children":"Interactive graph viewer"}]]}],["$","$L3",null,{"presets":{"basic_wiring":{"example":"examples/basic_wiring/app.mojo","graph":{"schema":"mjdi.graph/1","nodes":[{"service":"MessageRenderer","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":false,"valid":true,"problems":[]},{"service":"GreetingService","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":false,"valid":true,"problems":[]}],"edges":[{"consumer":"GreetingService","dependency":"MessageRenderer","relation":"inject","lifetime":"transient","provider":"class","provided":true}]},"dot":"digraph mjdi {\n  rankdir=LR;\n  node [shape=record, style=\"rounded,filled\", fontname=\"Helvetica\"];\n  \"MessageRenderer\" [label=\"{MessageRenderer|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"GreetingService\" [label=\"{GreetingService|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"GreetingService\" -> \"MessageRenderer\";\n}","output":"Hello, Mojo!","validation":{"fixture":"tests/compile_fail/cf_missing_provider.mojo","code":"# EXPECTED COMPILE FAILURE: missing provider\n# UserService depends on UnregisteredDep which has no provider.\nfrom mjdi import Container, Injectable, Inject, Registry\n\nstruct UnregisteredDep:\n    def __init__(out self):\n        pass\n\nstruct UserService(Injectable):\n    var dep: Inject[UnregisteredDep]\n\n    def __init__(out self):\n        self.dep = Inject[UnregisteredDep]()\n\ndef main() raises:\n    comptime reg = Registry().register[UserService]()\n    var app = Container[type_of(reg)]()\n    var _ = app.resolve[UserService]()\n","expected_fragment":"no provider is registered","compiler_rejection":"/home/z/my-project/mjdi/tests/compile_fail/cf_missing_provider.mojo:15:5: error: function instantiation failed\n./mjdi/container.mojo:176:13: note: constraint failed: mjdi: no provider is registered for 'UnregisteredDep'. Register it with Registry().register[...](or a value/factory/alias provider) before resolving it. [diagnostic MJDI-E011]\n/home/z/my-project/mjdi/.pixi/envs/default/bin/mojo: error: failed to run the pass manager"},"source":"$4","description":"The smallest complete wiring: two class providers, one Inject edge, compile-time validation"},"keyed_providers":{"example":"examples/keyed_providers/app.mojo","graph":{"schema":"mjdi.graph/1","nodes":[{"service":"Keyed[playground_export.Database, playground_export.PrimaryKey]","provider":"factory","registration":"register_keyed_factory[T, K, factory]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":false,"scope_required":false,"valid":true,"problems":[]},{"service":"Keyed[playground_export.Database, playground_export.AnalyticsKey]","provider":"factory","registration":"register_keyed_factory[T, K, factory]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":false,"scope_required":false,"valid":true,"problems":[]},{"service":"OrderService","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":false,"scope_required":false,"valid":true,"problems":[]},{"service":"AnalyticsService","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":false,"scope_required":false,"valid":true,"problems":[]}],"edges":[{"consumer":"OrderService","dependency":"Database (key: PrimaryKey)","relation":"inject","lifetime":"transient","provider":"factory","provided":true},{"consumer":"AnalyticsService","dependency":"Database (key: AnalyticsKey)","relation":"inject","lifetime":"transient","provider":"factory","provided":true}]},"dot":"digraph mjdi {\n  rankdir=LR;\n  node [shape=record, style=\"rounded,filled\", fontname=\"Helvetica\"];\n  \"Keyed[playground_export.Database, playground_export.PrimaryKey]\" [label=\"{Keyed[playground_export.Database, playground_export.PrimaryKey]|factory|transient}\", fillcolor=\"#e1d5e7\", style=\"rounded,filled\"];\n  \"Keyed[playground_export.Database, playground_export.AnalyticsKey]\" [label=\"{Keyed[playground_export.Database, playground_export.AnalyticsKey]|factory|transient}\", fillcolor=\"#e1d5e7\", style=\"rounded,filled\"];\n  \"OrderService\" [label=\"{OrderService|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"AnalyticsService\" [label=\"{AnalyticsService|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"OrderService\" -> \"Database (key: PrimaryKey)\";\n  \"AnalyticsService\" -> \"Database (key: AnalyticsKey)\";\n}","output":"order:primary-rows | stats:analytics-rows","validation":{"fixture":"tests/compile_fail/cf_duplicate_keyed.mojo","code":"# P2-01 negative: the same (service, key) pair registered twice\n# (MJDI-E004, keyed spelling).\nfrom mjdi import Container, Injectable, Registry\n\nstruct Database(Injectable):\n    def __init__(out self):\n        pass\n\nstruct PrimaryKey: pass\n\ncomptime reg = (\n    Registry()\n    .register_keyed[Database, PrimaryKey]()\n    .register_keyed[Database, PrimaryKey]()\n)\n\ndef main() raises:\n    var app = Container[type_of(reg)]()\n    pass\n","expected_fragment":"duplicate provider registration for","compiler_rejection":"/home/z/my-project/mjdi/tests/compile_fail/cf_duplicate_keyed.mojo:17:5: error: function instantiation failed\n./mjdi/keyed.mojo:388:9: note: constraint failed: mjdi: duplicate provider registration for 'Database' (key: 'PrimaryKey') — the (service, key) pair is already registered. Register additional implementations of the same abstraction under a different key. [diagnostic MJDI-E004]\n/home/z/my-project/mjdi/.pixi/envs/default/bin/mojo: error: failed to run the pass manager"},"source":"$5","description":"One service type, two compile-time key types: keyed/qualified registrations (P2-01/P2-02)"},"scope_hierarchy":{"example":"examples/scope_hierarchy/app.mojo","graph":{"schema":"mjdi.graph/1","nodes":[{"service":"Session","provider":"class","registration":"register[T]","lifetime":"scoped","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":true,"valid":true,"problems":[]},{"service":"Cache","provider":"class","registration":"register[T]","lifetime":"singleton","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":false,"valid":true,"problems":[]}],"edges":[]},"dot":"digraph mjdi {\n  rankdir=LR;\n  node [shape=record, style=\"rounded,filled\", fontname=\"Helvetica\"];\n  \"Session\" [label=\"{Session|class|scoped}\", fillcolor=\"#d5e8d4\", style=\"rounded,filled\"];\n  \"Cache\" [label=\"{Cache|class|singleton}\", fillcolor=\"#dae8fc\", style=\"rounded,filled\"];\n\n}","output":"scope:request-42\nsession:session\nchild session:session\nchild resolves after parent close: cache","validation":{"fixture":"tests/compile_fail/cf_singleton_depends_on_scoped.mojo","code":"# EXPECTED COMPILE FAILURE: singleton depending on a scoped provider\nfrom mjdi import Container, Injectable, Inject, Registry\nfrom mjdi.provider import provider_scope\n\nstruct ScopedDep(Injectable):\n    def __init__(out self):\n        pass\n\nstruct TopService(Injectable):\n    var dep: Inject[ScopedDep]\n    def __init__(out self):\n        self.dep = Inject[ScopedDep]()\n\ndef main() raises:\n    comptime reg = (\n        Registry()\n        .register[ScopedDep, provider_scope.scoped]()\n        .register[TopService, provider_scope.singleton]()\n    )\n    var app = Container[type_of(reg)]()\n","expected_fragment":"invalid lifetime relationship","compiler_rejection":"/home/z/my-project/mjdi/tests/compile_fail/cf_singleton_depends_on_scoped.mojo:14:5: error: function instantiation failed\n./mjdi/dependency_graph.mojo:157:21: note: constraint failed: mjdi: invalid lifetime relationship: singleton provider 'TopService' depends on scoped provider 'ScopedDep'. A singleton instance cannot depend on a per-scope instance because the scoped instance would outlive its scope. Make the dependency singleton or transient instead. [diagnostic MJDI-E016]\n/home/z/my-project/mjdi/.pixi/envs/default/bin/mojo: error: failed to run the pass manager"},"source":"$6","description":"Scoped and singleton providers, named request scopes and child scopes with copy-inherit ownership"},"assisted_reports":{"example":"examples/assisted_reports/app.mojo","graph":{"schema":"mjdi.graph/1","nodes":[{"service":"ReportRepository","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":false,"valid":true,"problems":[]},{"service":"Clock","provider":"class","registration":"register[T]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":true,"scope_required":false,"valid":true,"problems":[]},{"service":"DailyReport","provider":"assisted","registration":"register_assisted[T, P, factory]","lifetime":"transient","alias":false,"alias_target":null,"linear":false,"copyable":false,"scope_required":false,"valid":true,"problems":[]}],"edges":[{"consumer":"DailyReport","dependency":"ReportRepository","relation":"inject","lifetime":"transient","provider":"class","provided":true},{"consumer":"DailyReport","dependency":"Clock","relation":"inject","lifetime":"transient","provider":"class","provided":true}]},"dot":"digraph mjdi {\n  rankdir=LR;\n  node [shape=record, style=\"rounded,filled\", fontname=\"Helvetica\"];\n  \"ReportRepository\" [label=\"{ReportRepository|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"Clock\" [label=\"{Clock|class|transient}\", fillcolor=\"#f5f5f5\", style=\"rounded,filled\"];\n  \"DailyReport\" [label=\"{DailyReport|assisted|transient}\", fillcolor=\"#e8f5e9\", style=\"rounded,filled\"];\n  \"DailyReport\" -> \"ReportRepository\";\n  \"DailyReport\" -> \"Clock\";\n}","output":"t1:rows@postgres://prod","validation":{"fixture":"tests/compile_fail/cf_assisted_resolve.mojo","code":"# P2-07 negative: resolve[T]() on an assisted service is rejected at\n# compile time (MJDI-E026) — the runtime parameter is mandatory.\nfrom mjdi import Container, Injectable, Registry\n\nstruct ConnParam(Copyable, Movable, Deinitable):\n    var url: String\n    def __init__(out self, url: String):\n        self.url = url\n\nstruct Report(Injectable):\n    def __init__(out self):\n        pass\n\ndef make_report(cfg: ConnParam) raises -> Report:\n    return Report()\n\ncomptime reg = (\n    Registry()\n    .register_assisted[Report, ConnParam, make_report]()\n)\n\ndef main() raises:\n    var app = Container[type_of(reg)]()\n    var r = app.resolve[Report]()\n    pass\n","expected_fragment":"registered as an assisted service","compiler_rejection":"/home/z/my-project/mjdi/tests/compile_fail/cf_assisted_resolve.mojo:22:5: error: function instantiation failed\n./mjdi/assisted.mojo:261:9: note: constraint failed: mjdi: 'Report' is registered as an assisted service and cannot be resolved with resolve[T]() — its runtime construction parameter is mandatory. Construct it with container.assisted[T](param). [diagnostic MJDI-E026]\n/home/z/my-project/mjdi/.pixi/envs/default/bin/mojo: error: failed to run the pass manager"},"source":"$7","description":"Assisted injection: the caller supplies one runtime parameter, the container fills the rest (P2-07)"}},"provenance":{"mjdi_version":"0.10.0","mojo_version":"Mojo 1.2.0 (2016d0cd)","note":"All graph exports, outputs and compiler rejections above were produced by the real toolchain at release time and frozen into this artifact. The playground never compiles or executes code on the server."},"presetNames":["basic_wiring","keyed_providers","scope_hierarchy","assisted_reports"]}]]}],["$L8"],"$L9"]}],"loading":null,"isPartial":false}
8:["$","script","script-0",{"src":"/_next/static/chunks/07950c5833d10ce1.js","async":true}]
9:["$","$La",null,{"children":["$","$b",null,{"name":"Next.MetadataOutlet","children":"$@c"}]}]
c:null
