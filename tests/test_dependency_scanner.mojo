# Tests for the dependency scanner: field discovery and introspection.
from std.testing import assert_equal

from mjdi import Injectable, Inject
from mjdi.dependency_scanner import has_inject_fields, inject_field_count

struct Dep(Injectable):
    def __init__(out self):
        pass

struct NoFields(Injectable):
    def __init__(out self):
        pass

struct PlainOnly(Injectable):
    var x: Int

    def __init__(out self):
        self.x = 3

struct Single(Injectable):
    var dep: Inject[Dep]

    def __init__(out self):
        self.dep = Inject[Dep]()

struct Multiple(Injectable):
    var first: Inject[Dep]
    var second: Inject[Dep]
    var third: Inject[Dep]

    def __init__(out self):
        self.first = Inject[Dep]()
        self.second = Inject[Dep]()
        self.third = Inject[Dep]()

struct Mixed(Injectable):
    var dep: Inject[Dep]
    var plain: Int

    def __init__(out self):
        self.dep = Inject[Dep]()
        self.plain = 5

def main() raises:
    assert_equal(inject_field_count[NoFields](), 0, "no fields")
    assert_equal(inject_field_count[PlainOnly](), 0, "plain field only")
    assert_equal(inject_field_count[Single](), 1, "single marker")
    assert_equal(inject_field_count[Multiple](), 3, "three markers")
    assert_equal(inject_field_count[Mixed](), 1, "mixed struct counts markers only")

    assert_equal(has_inject_fields[Single](), True, "has markers")
    assert_equal(has_inject_fields[NoFields](), False, "no markers")

    print("PASS test_dependency_scanner")
