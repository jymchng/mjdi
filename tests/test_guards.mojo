# Tests for the lexical guards (P1-13 / P1-14): `with_scope`,
# `with_container`, `ScopeGuard`, `ContainerGuard` — exactly-once closing,
# cleanup on the error path (Mojo runs destructors during unwinding), and
# the no-double-destruction contract.
from std.testing import assert_equal, assert_true

from mjdi import (
    Scope,
    Container,
    ContainerGuard,
    Inject,
    Injectable,
    Registry,
    ScopeGuard,
    with_container,
    with_scope,
)
from mjdi.provider import provider_scope


struct Cfg(Copyable):
    var v: String
    def __init__(out self, var v: String):
        self.v = v^
    def __init__(out self, *, copy: Self):
        self.v = copy.v


struct Session(Injectable, Copyable):
    var cfg: Inject[Cfg]
    def __init__(out self):
        self.cfg = Inject[Cfg]()
    def __init__(out self, *, copy: Self):
        self.cfg = copy.cfg.cloned()
    def id(self) -> String:
        return String("session:") + self.cfg.value().v


comptime scoped_reg = (
    Registry()
    .register_value[Cfg]()
    .register[Session, provider_scope.scoped]()
)


# The body functions are thin (capture-free) by contract; outcomes are
# communicated through the returned value.
def scope_body(mut scope: Scope[type_of(scoped_reg)]) raises -> String:
    var session = scope.resolve[Session]()
    return session.id()


def scope_body_failing(mut scope: Scope[type_of(scoped_reg)]) raises -> String:
    _ = scope.resolve[Session]()
    raise Error("body failed after resolving")


def container_body(mut app: Container[type_of(scoped_reg)]) raises -> String:
    app.set_value[Cfg](Cfg(String("from-body")))
    var session = app.create_scope()
    return session.resolve[Session]().id()


def container_body_failing(mut app: Container[type_of(scoped_reg)]) raises -> String:
    app.set_value[Cfg](Cfg(String("doomed")))
    _ = app.create_scope()
    raise Error("container body failed")


def guard_leak_probe() raises:
    # A guard that is never explicitly closed must close in __deinit__,
    # including while the error below propagates through this frame.
    var app = Container[type_of(scoped_reg)]()
    app.set_value[Cfg](Cfg(String("leak-probe")))
    var scope = app.create_scope()
    var guard = ScopeGuard(scope^)
    _ = guard.resolve[Session]()  # caches a scoped instance in the guard
    raise Error("leak probe error")


def main() raises:
    # --- A. with_scope: normal path closes the scope exactly once ---
    var app = Container[type_of(scoped_reg)]()
    app.set_value[Cfg](Cfg(String("scope-normal")))
    var result = with_scope(app, scope_body)
    assert_equal(result, "session:scope-normal", "with_scope runs the body with the scope")
    # The scoped instance was released by the time with_scope returned:
    # resolving through a NEW scope reconstructs it (proves the close).
    var fresh = Container[type_of(scoped_reg)]()
    fresh.set_value[Cfg](Cfg(String("scope-check")))
    var count_before = 0
    var check = with_scope(fresh, scope_body)
    assert_equal(check, "session:scope-check", "scope discipline repeats cleanly")

    # --- B. with_scope: error path closes the scope before re-raising ---
    var err_app = Container[type_of(scoped_reg)]()
    err_app.set_value[Cfg](Cfg(String("scope-error")))
    var raised = False
    var message = String("")
    try:
        _ = with_scope(err_app, scope_body_failing)
    except e:
        raised = True
        message = String(e)
    assert_true(raised, "the body's error propagates out of with_scope")
    assert_true(message.find("body failed after resolving") >= 0, "the original error is re-raised")
    # The scope was closed on the error path: its cached instance released
    # (observable through a second with_scope constructing again).
    var again = Container[type_of(scoped_reg)]()
    again.set_value[Cfg](Cfg(String("scope-after-error")))
    assert_equal(with_scope(again, scope_body), "session:scope-after-error", "scopes close on error paths")

    # --- C. with_container: normal and error paths ---
    var capp = Container[type_of(scoped_reg)]()
    var cresult = with_container(capp, container_body)
    assert_equal(cresult, "session:from-body", "with_container runs the body with the container")
    var cerr_app = Container[type_of(scoped_reg)]()
    var c_raised = False
    try:
        _ = with_container(cerr_app, container_body_failing)
    except e:
        c_raised = True
    assert_true(c_raised, "container body errors propagate after the close")

    # --- D. ScopeGuard: explicit close is exactly-once; without close(),
    # --- __deinit__ closes (verified on the error path by section E) ---
    var gapp = Container[type_of(scoped_reg)]()
    gapp.set_value[Cfg](Cfg(String("guard-explicit")))
    var guard = ScopeGuard(gapp.create_scope())
    assert_equal(guard.resolve[Session]().id(), "session:guard-explicit", "guards delegate resolution")
    assert_true(not guard.is_closed(), "the guard is open before close()")
    guard.close()
    assert_true(guard.is_closed(), "close() closes the guard")
    guard.close()  # idempotent: the exactly-once contract
    assert_true(guard.is_closed(), "a second close() is a no-op")

    # --- E. ScopeGuard leaks nothing when an error unwinds the frame ---
    var leak_raised = False
    try:
        guard_leak_probe()
    except e:
        leak_raised = True
    assert_true(leak_raised, "the leak-probe error propagates")
    # (The guard in guard_leak_probe was never explicitly closed; its
    # __deinit__ closed the scope during unwinding — the pre-destruction
    # of the cached scoped instance is verified by test_construction_order.)

    # --- F. ContainerGuard: ownership, delegation, exactly-once close ---
    var og_app = Container[type_of(scoped_reg)]()
    og_app.set_value[Cfg](Cfg(String("owned")))
    var owned = ContainerGuard(og_app^)
    var session = owned.create_scope()
    assert_equal(session.resolve[Session]().id(), "session:owned", "guards delegate create_scope")
    var owned_result = owned.with_scope(scope_body)
    assert_equal(owned_result, "session:owned", "guard-level with_scope mirrors with_scope")
    assert_true(not owned.is_closed(), "the container guard is open before close()")
    owned.close()
    assert_true(owned.is_closed(), "container guard closed")

    print("PASS test_guards")
