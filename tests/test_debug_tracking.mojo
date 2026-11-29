# P0-03: lifecycle safety diagnostics — the opt-in `debug_tracking=True`
# specialization (see docs/lifecycle-safety-diagnostics.md).
#
# Contract under test:
# 1. Default (debug_tracking=False): debug_report() is empty,
#    debug_count() is 0, was_closed() still works, and no diagnostics are
#    produced — default behavior is unchanged.
# 2. Tracked container: cache insertions and releases are recorded in
#    order; close() records `release` entries plus `container-close`;
#    was_closed() transitions at close.
# 3. Tracked scope: the same contract with `scope-close`.
# 4. The destructor-time unclosed-resource diagnostics (MJDI-D001/D002)
#    are verified by tests/golden_debug_diagnostics.mojo through the
#    runner's golden-output check (they print at drop time, which an
#    in-process assertion cannot observe).
from std.testing import assert_equal

from mjdi import Container, Injectable, Registry
from mjdi.provider import provider_scope


struct Service(Injectable, Copyable):
    def __init__(out self):
        pass

    def __init__(out self, *, copy: Self):
        pass

    def ping(self) -> String:
        return "pong"


def main() raises:
    # --- 1: default specialization records nothing ---
    comptime dreg = Registry().register[Service, provider_scope.singleton]()
    var dapp = Container[type_of(dreg)]()
    _ = dapp.resolve[Service]()
    assert_equal(dapp.debug_count(), 0, "default specialization records no debug entries")
    assert_equal(dapp.debug_report(), "", "default debug report is empty")
    assert_equal(dapp.was_closed(), False, "was_closed still works in the default specialization")
    dapp.close()
    assert_equal(dapp.was_closed(), True, "was_closed transitions in the default specialization")
    assert_equal(dapp.debug_report(), "", "close records nothing in the default specialization")

    # --- 2: tracked container records insertions and releases in order ---
    comptime reg = Registry().register[Service, provider_scope.singleton]()
    var app = Container[type_of(reg), False, False, True, True]()
    _ = app.resolve[Service]()
    var report = app.debug_report()
    if report.find("cache-insert: Service") == -1:
        raise Error("tracked container must record the cache insertion:\n" + report)
    assert_equal(app.was_closed(), False, "tracked container starts open")
    app.close()
    report = app.debug_report()
    if report.find("release: Service") == -1:
        raise Error("tracked container must record the release:\n" + report)
    if report.find("container-close:  (1 cached instances released)") == -1:
        raise Error("tracked container must record the close entry:\n" + report)
    assert_equal(app.was_closed(), True, "close() transitions was_closed in the tracked container")
    assert_equal(app.debug_count() >= 3, True, "insertion + release + close entries recorded")
    assert_equal(app.resolve[Service]().ping(), "pong",
        "tracked container still resolves (re-construction after close)")

    # --- 3: tracked scope records its own lifecycle ---
    comptime sg = Registry().register[Service, provider_scope.scoped]()
    var sapp = Container[type_of(sg), False, False, True, True]()
    var scope = sapp.create_scope()
    if scope.debug_report().find("cache-insert") != -1:
        raise Error("a fresh scope has no cache insertions yet")
    _ = scope.resolve[Service]()
    if scope.debug_report().find("cache-insert: Service") == -1:
        raise Error("tracked scope must record the scoped cache insertion")
    if sapp.debug_report().find("scope-create") == -1:
        raise Error("the container records the scope-create entry")
    scope.close_scope()
    if scope.debug_report().find("release: Service") == -1:
        raise Error("tracked scope must record the release")
    if scope.debug_report().find("scope-close:  (1 cached instances released)") == -1:
        raise Error("tracked scope must record the close entry")

    # An unclosed tracked scope with a cached instance produces the MJDI-D002
    # destructor diagnostic at drop time — verified by the golden runner
    # entry; here we only pin that a closed scope is silent-by-contract
    # (close_scope ran, so the destructor has nothing to report).
    var quiet_scope = sapp.create_scope()
    _ = quiet_scope.resolve[Service]()
    quiet_scope.close_scope()

    # An unclosed tracked container whose caches are empty produces no
    # destructor diagnostic (nothing to report) — the golden file covers the
    # cached-instance case.
    var empty_tracked = Container[type_of(sg), False, False, True, True]()

    print("PASS test_debug_tracking")
