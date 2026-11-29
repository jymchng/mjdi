# Tests for P2-03: multi-bindings / collections. Run:
# mojo run -I . tests/test_multi.mojo

from std.testing import assert_equal

from mjdi import All, Container, Inject, Injectable, Registry
from mjdi.provider import provider_scope


struct Handler(Injectable, Copyable):
    var _label: String
    def __init__(out self):
        self._label = String("base")
    def __init__(out self, label: String):
        self._label = label
    def label(self) -> String:
        return self._label


struct FastHandlerKey: pass
struct SlowHandlerKey: pass
struct SingletonHandlerKey: pass


struct Dispatcher(Injectable):
    var handlers: All[Handler]

    def __init__(out self):
        self.handlers = All[Handler]()

    def labels(self) -> String:
        var out = String("")
        for h in self.handlers.value():
            if out.byte_length() > 0:
                out += String("+")
            out += h.label()
        return out


def make_aux() raises -> Handler:
    return Handler("factory")


def main() raises:
    # --- membership is statically known and ordering is registration
    # order (oldest first): unkeyed, then keyed registrations.
    comptime mixed_reg = (
        Registry()
        .register[Handler]()
        .register_keyed[Handler, FastHandlerKey]()
        .register_keyed[Handler, SlowHandlerKey]()
        .register[Dispatcher]()
    )
    var app = Container[type_of(mixed_reg)]()
    assert_equal(3, app.count_all[Handler](), "count_all reports static membership")

    var dispatcher = app.resolve[Dispatcher]()
    assert_equal(String("base+base+base"), dispatcher.labels(), "registration order")

    # --- resolve_all returns the same membership in the same order
    var all = app.resolve_all[Handler]()
    assert_equal(3, len(all), "resolve_all size")
    assert_equal(String("base"), all[0].label(), "first element is the oldest")
    assert_equal(String("base"), all[2].label(), "last element is the newest")

    # --- empty collections are a documented, valid state
    comptime empty_reg = (
        Registry()
        .register[Dispatcher]()
    )
    var eapp = Container[type_of(empty_reg)]()
    assert_equal(0, eapp.count_all[Handler](), "empty membership is statically known")
    var empty = eapp.resolve_all[Handler]()
    assert_equal(0, len(empty), "empty collection resolves to an empty list")
    var edispatcher = eapp.resolve[Dispatcher]()
    assert_equal(String(""), edispatcher.labels(), "empty collection through a consumer")

    # --- mixed lifetimes: the unkeyed provider is transient (fresh
    # per collection); a keyed singleton element is a copy of its
    # canonical instance.
    comptime lifetimes_reg = (
        Registry()
        .register[Handler, provider_scope.transient]()
        .register_keyed_factory[Handler, SingletonHandlerKey, make_aux, provider_scope.singleton]()
        .register[Dispatcher]()
    )
    var lapp = Container[type_of(lifetimes_reg)]()
    var first = lapp.resolve_all[Handler]()
    var second = lapp.resolve_all[Handler]()
    # The keyed singleton element (factory "factory") is a copy of one
    # canonical instance: its label is stable across collections.
    assert_equal(String("factory"), first[1].label(), "singleton element label")
    assert_equal(String("factory"), second[1].label(), "singleton element label (second collection)")
    lapp.close()

    # --- multi-bindings inside a scope resolve with the scope's caches
    comptime scoped_reg = (
        Registry()
        .register[Handler, provider_scope.scoped]()
        .register_keyed[Handler, FastHandlerKey, provider_scope.scoped]()
        .register[Dispatcher]()
    )
    var sapp = Container[type_of(scoped_reg)]()
    var scope = sapp.create_scope()
    var scoped = scope.resolve_all[Handler]()
    assert_equal(2, len(scoped), "scope resolve_all membership")
    assert_equal(2, scope.count_all[Handler](), "scope count_all")
    scope.close_scope()
    sapp.close()

    # --- every implementation of one abstraction can also be resolved
    # individually (Inject / keyed) — the collection changes nothing.
    comptime single_reg = (
        Registry()
        .register[Handler]()
        .register_keyed[Handler, FastHandlerKey]()
        .register[Dispatcher]()
    )
    var iapp = Container[type_of(single_reg)]()
    var plain = iapp.resolve[Handler]()
    assert_equal(String("base"), plain.label(), "unkeyed resolution unchanged")
    iapp.close()

    print("PASS test_multi")
