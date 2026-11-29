# Tests for compile-time graph validation on valid configurations.
from std.testing import assert_equal

from mjdi import Container, Injectable, Inject, Registry, validate_registry

struct Dep(Injectable):
    def __init__(out self):
        pass

struct Mid(Injectable):
    var dep: Inject[Dep]

    def __init__(out self):
        self.dep = Inject[Dep]()

struct Top(Injectable):
    var mid: Inject[Mid]

    def __init__(out self):
        self.mid = Inject[Mid]()

struct DeepGraph(Injectable):
    var top: Inject[Top]

    def __init__(out self):
        self.top = Inject[Top]()

struct Config(Copyable):
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url

def make_dep() raises -> Dep:
    return Dep()

def main() raises:
    # Valid graphs pass validation explicitly (compile-time; the call
    # elaborates without diagnostics).
    comptime ok1 = Registry().register[Dep]().register[Mid]().register[Top]().register[DeepGraph]()
    validate_registry[type_of(ok1)]()

    # Mixed provider kinds.
    comptime ok2 = (
        Registry()
        .register_value[Config]()
        .register_factory[Dep, make_dep]()
        .register[Mid]()
        .register[Top]()
        .register_alias[Mid, Top]()
    )
    validate_registry[type_of(ok2)]()

    # Validation also runs automatically on container construction, so
    # building these containers elaborates cleanly.
    var app1 = Container[type_of(ok1)]()
    var _ = app1.resolve[DeepGraph]()
    var app2 = Container[type_of(ok2)]()
    var _ = app2.resolve[Mid]()

    # Deep graph resolves.
    assert_equal(True, True, "valid configurations accepted")

    print("PASS test_dependency_graph")
