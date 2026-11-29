# Tests for lifecycle event tracing (P1-15) and cache statistics (P1-16):
# the `traced`/`collect_stats` container specializations, deterministic
# event ordering, counter accuracy across every provider kind, scope-level
# observation, zero interference with cache correctness, and the
# disabled-by-default contract (untraced containers record nothing and
# count nothing).
from std.testing import assert_equal, assert_true

from mjdi import Container, Inject, Injectable, InjectableLifecycle, Registry
from mjdi.testing import (
    assert_stats_line,
    assert_stats_line_scope,
    assert_trace_count,
    assert_trace_count_scope,
    assert_trace_last,
    assert_trace_last_scope,
)
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: String
    def __init__(out self, var v: String):
        self.v = v^
    def __init__(out self, *, copy: Self):
        self.v = copy.v


struct Widget(Copyable):
    var id: Int
    def __init__(out self, var id: Int):
        self.id = id
    def __init__(out self, *, copy: Self):
        self.id = copy.id


def make_widget() raises -> Widget:
    return Widget(9)


struct Repo(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()


struct Cached(Injectable, Copyable, InjectableLifecycle):
    var cfg: Inject[Cfg]
    var stamp: String
    def __init__(out self):
        self.cfg = Inject[Cfg]()
        self.stamp = "unset"
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()
        self.stamp = copy.stamp
    def post_construct(mut self) raises:
        self.stamp = String("wired:") + self.cfg.value().v
    def pre_destruct(mut self):
        print("pre-destruct:", self.stamp)


struct App(Injectable):
    var repo: Inject[Repo]
    def __init__(out self):
        self.repo = Inject[Repo]()
    def run(self) -> String:
        return self.repo.value().cfg.value().v


comptime obs_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Repo, provider_scope.singleton]()
    .register[App]()
)

comptime hook_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Cached, provider_scope.singleton]()
)

comptime factory_reg = (
    Registry()
    .register_factory[Widget, make_widget, provider_scope.singleton]()
)


def main() raises:
    # --- A. disabled by default: an untraced container records nothing and
    # --- counts nothing ---
    var plain = Container[type_of(obs_reg)]()
    plain.set_value[Cfg](Cfg(String("x")))
    _ = plain.resolve[App]()
    _ = plain.resolve[App]()
    assert_equal(plain.trace_count(), 0, "no events when tracing is disabled")
    assert_equal(
        plain.stats_report(),
        "hits=0 misses=0 constructions=0 insertions=0 releases=0 factory_runs=0 scope_creations=0",
        "no counters when stats are disabled",
    )

    # --- B. traced + stats: the full lifecycle sequence of a nested
    # --- resolution, in deterministic order ---
    var app = Container[type_of(obs_reg), True, True]()
    app.set_value[Cfg](Cfg(String("db")))
    var a1 = app.resolve[App]()
    var a2 = app.resolve[App]()
    assert_equal(a1.run(), "db", "resolution correctness is unaffected by tracing")

    # Event 0: the value configuration.
    assert_equal(app.trace_event(0), "value-set: Cfg (value slot configured)", "value-set event")
    # Events 1..5: the first resolution (transient App over singleton Repo):
    # App construction starts, its dependency constructs, the empty cache
    # misses, the canonical instance is stored, and a copy is handed out.
    assert_equal(app.trace_event(1), "construct: App (Injectable.create wiring)", "App construction event")
    assert_equal(app.trace_event(2), "construct: Repo (Injectable.create wiring)", "dependency construction event")
    assert_equal(app.trace_event(3), "cache-miss: Repo (cache slot empty — constructing)", "cache miss event")
    assert_equal(app.trace_event(4), "cache-insert: Repo (canonical instance stored)", "cache insertion event")
    assert_equal(app.trace_event(5), "cache-hit: Repo (copy of the cached canonical instance)", "copy handed out after the insertion")
    # Events 6..7: the second resolution (transient reconstruct, cached dep).
    assert_equal(app.trace_event(6), "construct: App (Injectable.create wiring)", "transient reconstruction event")
    assert_equal(app.trace_event(7), "cache-hit: Repo (copy of the cached canonical instance)", "second resolution is served from the cache")

    assert_equal(app.trace_count(), 8, "the full deterministic event sequence")
    assert_equal(app.trace_overflowed(), False, "no events were dropped")
    assert_stats_line(app, "hits=2")
    assert_stats_line(app, "misses=1")
    assert_stats_line(app, "constructions=3")
    assert_stats_line(app, "insertions=1")

    # --- C. lifecycle hooks appear in the trace: post_construct after
    # --- construction, pre-destruct before release ---
    var hooks = Container[type_of(hook_reg), True, True]()
    hooks.set_value[Cfg](Cfg(String("hooked")))
    _ = hooks.resolve[Cached]()
    assert_equal(
        hooks.trace_event(2),
        "post-construct: Cached (lifecycle hook finished)",
        "post_construct is traced right after construction",
    )
    # marker: "pre-destruct: wired:hooked"
    hooks.close()
    assert_trace_last(hooks, "container-close")
    assert_true(
        hooks.trace_report().find("pre-destruct: Cached (cached canonical instance released)") >= 0,
        "pre-destruct events are recorded per released instance",
    )
    assert_stats_line(hooks, "releases=1")

    # --- D. factory runs are traced and counted ---
    var fact = Container[type_of(factory_reg), True, True]()
    _ = fact.resolve[Widget]()
    assert_trace_count(fact, 4)
    assert_equal(fact.trace_event(0), "factory-run: Widget (factory provider executing)", "factory run event")
    assert_equal(fact.trace_event(1), "cache-miss: Widget (cache slot empty — constructing)", "factory product cache miss")
    assert_equal(fact.trace_event(2), "cache-insert: Widget (canonical instance stored)", "factory product insertion")
    assert_equal(fact.trace_event(3), "cache-hit: Widget (copy of the cached canonical instance)", "factory product copy handed out")
    assert_stats_line(fact, "factory_runs=1")

    # --- E. scope events: creation, scoped resolution, closure ---
    comptime scope_reg = (
        Registry()
        .register_value[Cfg]()
        .register[Cached, provider_scope.scoped]()
    )
    var sapp = Container[type_of(scope_reg), True, True]()
    sapp.set_value[Cfg](Cfg(String("s")))
    var scope = sapp.create_scope()
    assert_trace_last(sapp, "scope-create")
    assert_stats_line(sapp, "scope_creations=1")
    _ = scope.resolve[Cached]()
    assert_equal(scope.trace_count(), 5, "the scope records its own resolution sequence")
    assert_trace_count_scope(scope, 5)
    assert_equal(scope.trace_overflowed(), False, "the scope trace is not truncated")
    assert_trace_last_scope(scope, "cache-hit: Cached")
    # marker: "pre-destruct: wired:s"
    scope.close_scope()
    assert_trace_last_scope(scope, "scope-close")
    assert_stats_line_scope(scope, "releases=1")

    # --- F. close() releases: stats accumulate correctly ---
    app.close()
    assert_stats_line(app, "releases=1")

    # --- G. reset semantics: stats clear, trace survives ---
    var reset_app = Container[type_of(obs_reg), False, True]()
    reset_app.set_value[Cfg](Cfg(String("r")))
    _ = reset_app.resolve[App]()
    reset_app.reset_stats()
    assert_equal(
        reset_app.stats_report(),
        "hits=0 misses=0 constructions=0 insertions=0 releases=0 factory_runs=0 scope_creations=0",
        "reset_stats clears every counter",
    )

    print("PASS test_observability")
