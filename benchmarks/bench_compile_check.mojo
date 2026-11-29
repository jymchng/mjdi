# mjdi dependency-graph benchmark fixture: a twelve-service nested graph
# whose validation runs at container construction. `mojo build` of this
# file measures the compile-time graph-validation cost (missing-provider,
# cycle, and lifetime checks across the whole registry).
#
# Run from the project root:
#
#     mojo run -I . benchmarks/bench_compile_check.mojo

from mjdi import Container, Inject, Injectable, Registry
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: String
    def __init__(out self, var v: String):
        self.v = v^
    def __init__(out self, *, copy: Self):
        self.v = copy.v


struct L1(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()


struct L2(Injectable, Copyable):
    var l1: Inject[L1]
    def __init__(out self):
        self.l1 = Inject[L1]()
    def __init__(out self, *, copy: Self):
        self.l1 = copy.l1.cloned()


struct L3(Injectable):
    var l2: Inject[L2]
    def __init__(out self):
        self.l2 = Inject[L2]()


struct LeafA(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct LeafB(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct LeafC(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass


struct MidA(Injectable):
    var a: Inject[LeafA]
    var b: Inject[LeafB]
    def __init__(out self):
        self.a = Inject[LeafA]()
        self.b = Inject[LeafB]()


struct MidB(Injectable):
    var c: Inject[LeafC]
    var l2: Inject[L2]
    def __init__(out self):
        self.c = Inject[LeafC]()
        self.l2 = Inject[L2]()


struct MidC(Injectable):
    var mid_a: Inject[MidA]
    var mid_b: Inject[MidB]
    def __init__(out self):
        self.mid_a = Inject[MidA]()
        self.mid_b = Inject[MidB]()


struct WorkerA(Injectable):
    var mid_c: Inject[MidC]
    def __init__(out self):
        self.mid_c = Inject[MidC]()


struct WorkerB(Injectable):
    var mid_c: Inject[MidC]
    var l3: Inject[L3]
    def __init__(out self):
        self.mid_c = Inject[MidC]()
        self.l3 = Inject[L3]()


struct Api(Injectable):
    var wa: Inject[WorkerA]
    var wb: Inject[WorkerB]
    def __init__(out self):
        self.wa = Inject[WorkerA]()
        self.wb = Inject[WorkerB]()


comptime bench_registry = (
    Registry()
    .register_value[Cfg]()
    .register[L1, provider_scope.singleton]()
    .register[L2, provider_scope.singleton]()
    .register[L3]()
    .register[LeafA, provider_scope.singleton]()
    .register[LeafB, provider_scope.singleton]()
    .register[LeafC, provider_scope.singleton]()
    .register[MidA]()
    .register[MidB, provider_scope.scoped]()
    .register[MidC]()
    .register[WorkerA]()
    .register[WorkerB]()
    .register[Api]()
)


def main() raises:
    var app = Container[type_of(bench_registry)]()
    app.set_value[Cfg](Cfg("bench"))
    print("resolved:", app.resolve[Api]().wa.value().mid_c.value().mid_a.value().a.value().cfg.value().v)
