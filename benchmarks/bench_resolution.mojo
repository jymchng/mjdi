# ===----------------------------------------------------------------------=== #
# mjdi benchmark suite: runtime resolution paths (P1-17).
# ===----------------------------------------------------------------------=== #
# Measures the per-operation cost of every resolution path:
#
# - transient resolution (nested three-layer class-provider graph),
# - singleton resolution (cache hit path),
# - singleton cold cycle (miss + construct + release),
# - scoped resolution (cache hit path),
# - scope lifecycle (create + resolve + close),
# - factory resolution (transient factory),
# - cached factory resolution (singleton factory, hit path),
# - alias resolution (singleton target, hit path),
# - `with_scope` guard lifecycle (create + resolve + close through the
#   lexical guard).
#
# Methodology: every benchmark warms up first (the first resolution
# constructs and caches canonical instances), then measures `ITERATIONS`
# operations with `perf_counter_ns` and reports the mean nanoseconds per
# operation. Every measured operation goes through an `@inline(.never)`
# helper so the compiler cannot eliminate or hoist the loop body — without
# that guard, Mojo's optimizer removes the observable effect of the
# resolution entirely and the measurement collapses to zero.
#
# Run on quiet hardware and compare the printed table before/after a
# change; `benchmarks/run_benchmarks.sh` additionally times compile-time
# graph validation (`mojo build` of a nested graph) and records the
# toolchain. See `benchmarks/RESULTS.md` for the recorded baseline-versus-
# current results and the hardware notes.
#
# Run from the project root:
#
#     mojo run -I . benchmarks/bench_resolution.mojo
#

from std.time import perf_counter_ns

from mjdi import Container, Inject, Injectable, Registry, Scope, with_scope
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: Int
    def __init__(out self, var v: Int):
        self.v = v
    def __init__(out self, *, copy: Self):
        self.v = copy.v


struct Leaf(Injectable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def work(self) -> Int:
        return self.cfg.value().v + 1


struct SingletonLeaf(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()
    def work(self) -> Int:
        return self.cfg.value().v + 1


struct ScopedLeaf(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()


struct Middle(Injectable):
    var leaf: Inject[Leaf]
    def __init__(out self):
        self.leaf = Inject[Leaf]()


struct Top(Injectable):
    var middle: Inject[Middle]
    def __init__(out self):
        self.middle = Inject[Middle]()
    def run(self) -> Int:
        return self.middle.value().leaf.value().work()


struct Aliased(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()


struct Product(Copyable):
    var n: Int
    def __init__(out self, var n: Int):
        self.n = n
    def __init__(out self, *, copy: Self):
        self.n = copy.n


def make_product() raises -> Product:
    return Product(5)


comptime transient_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Leaf]()
    .register[Middle]()
    .register[Top]()
)

comptime singleton_reg = (
    Registry()
    .register_value[Cfg]()
    .register[SingletonLeaf, provider_scope.singleton]()
)

comptime scoped_reg = (
    Registry()
    .register_value[Cfg]()
    .register[ScopedLeaf, provider_scope.scoped]()
)

comptime factory_reg = Registry().register_factory[Product, make_product]()

comptime cached_factory_reg = (
    Registry()
    .register_factory[Product, make_product, provider_scope.singleton]()
)

comptime alias_reg = (
    Registry()
    .register_value[Cfg]()
    .register[SingletonLeaf, provider_scope.singleton]()
    .register_alias[Aliased, SingletonLeaf]()
)


# --- opaque operations (never inlined, so the timing loops survive) ---


@inline(.never)
def op_transient(mut app: Container[type_of(transient_reg)]) raises -> Int:
    return app.resolve[Top]().run()


@inline(.never)
def op_singleton(mut app: Container[type_of(singleton_reg)]) raises -> Int:
    return app.resolve[SingletonLeaf]().work()


@inline(.never)
def op_singleton_cold(mut app: Container[type_of(singleton_reg)]) raises -> Int:
    var value = app.resolve[SingletonLeaf]().work()
    app.close()
    return value


@inline(.never)
def op_scoped(mut scope: Scope[type_of(scoped_reg)]) raises -> Int:
    var leaf = scope.resolve[ScopedLeaf]()
    return leaf.cfg.value().v


@inline(.never)
def op_scope_lifecycle(mut app: Container[type_of(scoped_reg)]) raises -> Int:
    var scope = app.create_scope()
    var leaf = scope.resolve[ScopedLeaf]()
    scope.close_scope()
    return leaf.cfg.value().v


@inline(.never)
def op_factory(mut app: Container[type_of(factory_reg)]) raises -> Int:
    return app.resolve[Product]().n


@inline(.never)
def op_cached_factory(mut app: Container[type_of(cached_factory_reg)]) raises -> Int:
    return app.resolve[Product]().n


@inline(.never)
def op_alias(mut app: Container[type_of(alias_reg)]) raises -> Int:
    return app.resolve[Aliased]().cfg.value().v


@inline(.never)
def op_with_scope(mut app: Container[type_of(scoped_reg)]) raises -> Int:
    return with_scope(app, with_scope_body)


def with_scope_body(mut scope: Scope[type_of(scoped_reg)]) raises -> Int:
    var leaf = scope.resolve[ScopedLeaf]()
    return leaf.cfg.value().v


def report(label: String, iterations: Int, total_ns: Int):
    var per_op = total_ns / iterations
    print(label + String(": ") + String(per_op) + String(" ns/op (") + String(iterations) + String(" iterations)"))


def bench_transient(iterations: Int) raises:
    var app = Container[type_of(transient_reg)]()
    app.set_value[Cfg](Cfg(1))
    var sink = op_transient(app)  # warmup
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_transient(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("transient resolution (nested 3-layer graph)", iterations, t1 - t0)


def bench_singleton_hit(iterations: Int) raises:
    var app = Container[type_of(singleton_reg)]()
    app.set_value[Cfg](Cfg(2))
    var sink = op_singleton(app)  # construct + cache
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_singleton(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("singleton resolution (cache hit path)", iterations, t1 - t0)


def bench_singleton_miss(iterations: Int) raises:
    var app = Container[type_of(singleton_reg)]()
    app.set_value[Cfg](Cfg(3))
    var sink = op_singleton_cold(app)  # warmup
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_singleton_cold(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("singleton cold cycle (miss + construct + release)", iterations, t1 - t0)


def bench_scoped_hit(iterations: Int) raises:
    var app = Container[type_of(scoped_reg)]()
    app.set_value[Cfg](Cfg(4))
    var scope = app.create_scope()
    var sink = op_scoped(scope)
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_scoped(scope)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("scoped resolution (cache hit path)", iterations, t1 - t0)
    scope.close_scope()


def bench_scope_lifecycle(iterations: Int) raises:
    var app = Container[type_of(scoped_reg)]()
    app.set_value[Cfg](Cfg(5))
    var sink = op_scope_lifecycle(app)
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_scope_lifecycle(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("scope lifecycle (create + resolve + close)", iterations, t1 - t0)


def bench_factory(iterations: Int) raises:
    var app = Container[type_of(factory_reg)]()
    var sink = op_factory(app)  # warmup
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_factory(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("factory resolution (transient)", iterations, t1 - t0)


def bench_cached_factory(iterations: Int) raises:
    var app = Container[type_of(cached_factory_reg)]()
    var sink = op_cached_factory(app)  # construct + cache
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_cached_factory(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("cached factory resolution (hit path)", iterations, t1 - t0)


def bench_alias(iterations: Int) raises:
    var app = Container[type_of(alias_reg)]()
    app.set_value[Cfg](Cfg(6))
    var sink = op_alias(app)  # construct + cache
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_alias(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("alias resolution (singleton target, hit path)", iterations, t1 - t0)


def bench_with_scope(iterations: Int) raises:
    var app = Container[type_of(scoped_reg)]()
    app.set_value[Cfg](Cfg(7))
    var sink = op_with_scope(app)
    var t0 = perf_counter_ns()
    for i in range(iterations):
        sink += op_with_scope(app)
    var t1 = perf_counter_ns()
    if sink == -1:
        print("unreachable")
    report("with_scope guard (create + resolve + close)", iterations, t1 - t0)


def main() raises:
    comptime ITERATIONS = 50_000
    print("=== mjdi resolution benchmarks ===")
    bench_transient(ITERATIONS)
    bench_singleton_hit(ITERATIONS)
    bench_singleton_miss(ITERATIONS)
    bench_scoped_hit(ITERATIONS)
    bench_scope_lifecycle(ITERATIONS)
    bench_factory(ITERATIONS)
    bench_cached_factory(ITERATIONS)
    bench_alias(ITERATIONS)
    bench_with_scope(ITERATIONS)
    print("=== benchmarks complete ===")
