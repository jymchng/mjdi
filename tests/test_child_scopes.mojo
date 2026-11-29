# Tests for P2-10: named scopes and child scopes. Run:
# mojo run -I . tests/test_child_scopes.mojo

from std.testing import assert_equal, assert_true

from mjdi import Container, Inject, Injectable, InjectableLifecycle, Registry
from mjdi.provider import provider_scope


struct Counter(Injectable, Copyable, InjectableLifecycle):
    var _n: Int
    var _tag: String

    def __init__(out self):
        self._n = 0
        self._tag = String("fresh")

    def __init__(out self, tag: String):
        self._n = 0
        self._tag = tag

    def tag(self) -> String:
        return self._tag

    def post_construct(mut self) raises:
        self._n = 1

    def pre_destruct(mut self):
        print("pre-destruct:" + self._tag)


struct ScopedWorker(Injectable, Copyable, InjectableLifecycle):
    var _id: Int

    def __init__(out self):
        self._id = 7

    def __init__(out self, id: Int):
        self._id = id

    def id(self) -> Int:
        return self._id

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        print("scoped-release:" + String(self._id))


def main() raises:
    comptime reg = (
        Registry()
        .register[Counter, provider_scope.singleton]()
        .register[ScopedWorker, provider_scope.scoped]()
    )
    var app = Container[type_of(reg)]()

    # --- named scopes: names are diagnostics metadata, visible through
    # scope_name()
    var scope = app.create_scope("request-1")
    assert_equal(String("request-1"), scope.scope_name(), "named scope reports its name")

    # unnamed scopes keep the empty string
    var unnamed = app.create_scope()
    assert_equal(String(""), unnamed.scope_name(), "unnamed scope has no name")

    # --- per-context singletons: the scope caches its own Counter
    var scope_counter = scope.resolve[Counter]()
    assert_equal(String("fresh"), scope_counter.tag(), "scope constructs its own singleton")

    # --- child scopes: copy-inheritance
    var child = scope.child_scope()
    # The parent's already-resolved Counter is copied into the child:
    var child_counter = child.resolve[Counter]()
    assert_equal(String("fresh"), child_counter.tag(), "child inherited the parent's resolved singleton")

    # --- new resolutions in the child are child-local
    var child_worker = child.resolve[ScopedWorker]()
    assert_equal(7, child_worker.id(), "child resolves its own scoped instance")

    # --- parent closure never touches the child's copies (the child owns
    # every copy outright; nothing is borrowed)
    scope.close_scope()
    var after_close = child.resolve[ScopedWorker]()
    assert_equal(7, after_close.id(), "child unaffected by parent closure")

    # --- the child closes exactly its own cache
    child.close_scope()
    unnamed.close_scope()

    app.close()
    print("PASS test_child_scopes")
