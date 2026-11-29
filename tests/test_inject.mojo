# Tests for Inject[T]: declaration, resolution, and runtime states.
from std.testing import assert_equal

from mjdi import Container, Injectable, Inject, Registry
from mjdi import DependencyResolver

struct Dep(Injectable):
    var tag: String

    def __init__(out self):
        self.tag = "default"

    def __init__(out self, var tag: String):
        self.tag = tag^

    def tag_value(self) -> String:
        return self.tag

struct OneDep(Injectable):
    var dep: Inject[Dep]

    def read(self) -> String:
        return self.dep.value().tag_value()

struct TwoDeps(Injectable):
    var first: Inject[Dep]
    var second: Inject[Dep]

    def read(self) -> String:
        return self.first.value().tag_value() + "|" + self.second.value().tag_value()

struct NestedDep(Injectable):
    var inner: Inject[OneDep]

    def read(self) -> String:
        return "nested(" + self.inner.value().read() + ")"

struct ThreeLevels(Injectable):
    var inner: Inject[NestedDep]

    def read(self) -> String:
        return "[" + self.inner.value().read() + "]"

def main() raises:
    comptime reg = (
        Registry()
        .register[Dep]()
        .register[OneDep]()
        .register[TwoDeps]()
        .register[NestedDep]()
    )
    var app = Container[type_of(reg)]()

    # Unresolved markers constructed directly report their state.
    var unresolved = Inject[Dep]()
    assert_equal(unresolved.is_resolved(), False, "fresh marker is unresolved")

    # Single dependency.
    var one = app.resolve[OneDep]()
    assert_equal(one.read(), "default", "single dependency resolved")
    assert_equal(one.dep.is_resolved(), True, "marker resolved by container")

    # Multiple dependencies of the same type get separate instances
    # (transient default).
    var two = app.resolve[TwoDeps]()
    assert_equal(two.read(), "default|default", "two dependencies resolved")

    # Dependency of a dependency.
    var nested = app.resolve[NestedDep]()
    assert_equal(nested.read(), "nested(default)", "nested dependency graph")

    # Nested dependency of a nested dependency (3 levels).
    comptime reg3 = Registry().register[Dep]().register[OneDep]().register[NestedDep]().register[ThreeLevels]()
    var app3 = Container[type_of(reg3)]()
    var deep = app3.resolve[ThreeLevels]()
    assert_equal(deep.read(), "[nested(default)]", "three-level graph")

    print("PASS test_inject")
