# Tests for the Injectable trait and construction contract.
from std.testing import assert_equal

from mjdi import Container, DependencyResolver, Injectable, Inject, Registry, resolve_dependencies
from mjdi.dependency_scanner import has_inject_fields, inject_field_count

struct PlainRepo(Injectable):
    def find(self) -> String:
        return String("repo")

struct CountingService(Injectable):
    var repo: Inject[PlainRepo]

    def use(self) -> String:
        return self.repo.value().find()

# Custom construction override: the type declares an Inject field but builds
# the dependency itself, proving the escape hatch works.
struct CustomService(Injectable):
    var repo: Inject[PlainRepo]

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        var instance = Self()
        instance.repo = Inject[PlainRepo](PlainRepo())
        return instance^

    def use(self) -> String:
        return "custom-" + self.repo.value().find()

def main() raises:
    # Trait conformance checks (compile-time).
    comptime assert conforms_to(PlainRepo, Injectable), "PlainRepo must be Injectable"
    comptime assert conforms_to(CountingService, Injectable), "CountingService must be Injectable"
    comptime assert conforms_to(PlainRepo, Defaultable), "Injectable requires Defaultable"

    # Scanner introspection.
    assert_equal(inject_field_count[PlainRepo](), 0, "PlainRepo has no Inject fields")
    assert_equal(inject_field_count[CountingService](), 1, "CountingService has one Inject field")
    assert_equal(has_inject_fields[CountingService](), True, "has_inject_fields")
    assert_equal(has_inject_fields[PlainRepo](), False, "no inject fields")

    # Default construction through a container.
    comptime reg = Registry().register[PlainRepo]().register[CountingService]()
    var app = Container[type_of(reg)]()
    var service = app.resolve[CountingService]()
    assert_equal(service.use(), "repo", "default construction wires dependencies")

    # Public resolve_dependencies entry point.
    var direct = resolve_dependencies[CountingService](app)
    assert_equal(direct.use(), "repo", "resolve_dependencies works")

    # Custom construction override.
    comptime reg2 = Registry().register[PlainRepo]().register[CustomService]()
    var app2 = Container[type_of(reg2)]()
    var custom = app2.resolve[CustomService]()
    assert_equal(custom.use(), "custom-repo", "custom create override is honored")

    print("PASS test_injectable")
