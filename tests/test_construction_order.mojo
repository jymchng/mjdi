# Tests for the construction ordering contract (P1-18): deterministic
# construction and destruction behavior, verified with lifecycle traces
# and hook markers rather than prose:
#
# - dependency construction completes before the dependent's wiring finishes
#   (a dependency's `post_construct` runs before its consumer's);
# - `post_construct` runs in depth-first dependency order;
# - `pre_destruct` at close runs in REVERSE registration order (the most
#   recently registered provider releases first — register dependencies
#   before dependents and dependents release while their dependencies are
#   still cached);
# - factory execution order and cache initialization order are resolution
#   order;
# - scope cleanup and container cleanup follow the same rule.
from std.testing import assert_equal, assert_true

from mjdi import (
    Container,
    Inject,
    Injectable,
    InjectableLifecycle,
    Registry,
    Scope,
)
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: String
    def __init__(out self, var v: String):
        self.v = v^
    def __init__(out self, *, copy: Self):
        self.v = copy.v


# Lifecycle-aware services recording their hook order through the trace
# event stream (post-construct events) and printed markers
# (pre-destruct events, in release order).
struct Base(Injectable, Copyable, InjectableLifecycle):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()
    def post_construct(mut self) raises:
        pass
    def pre_destruct(mut self):
        print("pre-destruct: Base")


struct Middle(Injectable, Copyable, InjectableLifecycle):
    var base: Inject[Base]
    def __init__(out self):
        self.base = Inject[Base]()
    def __init__(out self, *, copy: Self):
        self.base = copy.base.cloned()
    def post_construct(mut self) raises:
        pass
    def pre_destruct(mut self):
        print("pre-destruct: Middle")


struct Top(Injectable, Copyable, InjectableLifecycle):
    var middle: Inject[Middle]
    def __init__(out self):
        self.middle = Inject[Middle]()
    def __init__(out self, *, copy: Self):
        self.middle = copy.middle.cloned()
    def post_construct(mut self) raises:
        pass
    def pre_destruct(mut self):
        print("pre-destruct: Top")


comptime layered_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Base, provider_scope.singleton]()
    .register[Middle, provider_scope.singleton]()
    .register[Top, provider_scope.singleton]()
)


# Factory execution order probe: two cached factories, resolved in a fixed
# order, must run in that order.
struct F1(Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct F2(Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


def make_f1() raises -> F1:
    print("factory: F1")
    return F1()


def make_f2() raises -> F2:
    print("factory: F2")
    return F2()


comptime factory_reg = (
    Registry()
    .register_factory[F1, make_f1, provider_scope.singleton]()
    .register_factory[F2, make_f2, provider_scope.singleton]()
)


def main() raises:
    # --- A. dependencies construct (and finish their post_construct)
    # --- before the dependent's construction completes: post-construct
    # --- events appear in depth-first order (Base, Middle, Top) ---
    var app = Container[type_of(layered_reg), True]()
    app.set_value[Cfg](Cfg(String("layered")))
    _ = app.resolve[Top]()

    # Trace events (0-based): value-set, then the depth-first sequence —
    # construction ENTRY order is Top, Middle, Base (DFS pre-order), while
    # COMPLETION order is Base, Middle, Top (DFS post-order: every
    # dependency's post_construct runs before its consumer's), and the
    # cache initializes innermost-first (Base cached before Middle before
    # Top).
    assert_equal(app.trace_event(1), "construct: Top (Injectable.create wiring)", "construction entry order is depth-first")
    assert_equal(app.trace_event(2), "construct: Middle (Injectable.create wiring)", "middle enters second")
    assert_equal(app.trace_event(3), "construct: Base (Injectable.create wiring)", "the dependency enters last (deepest)")
    assert_equal(app.trace_event(4), "post-construct: Base (lifecycle hook finished)", "the dependency completes wiring FIRST")
    assert_equal(app.trace_event(5), "cache-miss: Base (cache slot empty — constructing)", "the innermost cache initializes first")
    assert_equal(app.trace_event(6), "cache-insert: Base (canonical instance stored)", "Base caches before its consumers")
    assert_equal(app.trace_event(8), "post-construct: Middle (lifecycle hook finished)", "middle completes after its dependency")
    assert_equal(app.trace_event(12), "post-construct: Top (lifecycle hook finished)", "the dependent completes LAST")
    assert_equal(app.trace_count(), 16, "the full deterministic construction sequence")

    # --- B. container close releases in reverse registration order:
    # --- Top (most recent) -> Middle -> Base (dependencies stay cached
    # --- while their dependents release) ---
    app.close()

    # --- C. scope cleanup follows the same rule ---
    var sapp = Container[type_of(layered_reg), True]()
    sapp.set_value[Cfg](Cfg(String("scoped-layered")))
    var scope = sapp.create_scope()
    _ = scope.resolve[Top]()
    scope.close_scope()

    # --- D. factory execution order follows resolution order; cache
    # --- initialization order is the first-resolution order ---
    var fapp = Container[type_of(factory_reg), True, True]()
    _ = fapp.resolve[F1]()
    _ = fapp.resolve[F2]()
    _ = fapp.resolve[F1]()
    assert_equal(fapp.trace_event(0), "factory-run: F1 (factory provider executing)", "first factory runs first")
    assert_equal(fapp.trace_event(4), "factory-run: F2 (factory provider executing)", "second factory runs second")
    assert_equal(fapp.trace_count(), 9, "cached factories run once; a cached re-resolution is one hit")
    assert_true(fapp.stats_report().find("factory_runs=2") >= 0, "two factory runs total")

    # --- E. closing is non-terminal: after close, the same deterministic
    # --- construction order replays (cache initialization order after a
    # --- close follows the next resolution order) ---
    var re_app = Container[type_of(layered_reg), True]()
    re_app.set_value[Cfg](Cfg(String("re")))
    _ = re_app.resolve[Top]()
    assert_equal(re_app.trace_count(), 16, "the first construction sequence")
    re_app.close()
    _ = re_app.resolve[Top]()
    assert_equal(re_app.trace_count(), 35, "construction replays in the same order after a close (20 + 15)")

    print("PASS test_construction_order")
