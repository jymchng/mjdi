# P0-04: deterministic close semantics — the complete behavioral contract of
# Container.close() and Scope.close_scope(), pinned by tests.
#
# Contract under test (see docs/close-semantics.md):
# 1. close() releases every cached canonical instance with pre_destruct,
#    in reverse registration order (newest first).
# 2. close() is idempotent: a repeated close releases nothing (the slots
#    are already empty) — no double destruction, no second pre_destruct.
# 3. Resolution after close is valid and re-constructs (close is a
#    non-terminal release, not a shutdown).
# 4. Value slots survive close (configuration, not lifecycle state).
# 5. was_closed() transitions False -> True exactly at the first close and
#    stays True.
# 6. Consumer copies held outside the container are independent values:
#    closing while a copy is "active" never affects the copy.
# 7. close() with nothing cached is a no-op (and still flips was_closed).
# 8. Scopes are independent release owners: container.close() does not
#    close scopes, scope.close_scope() does not release container caches,
#    and both may be closed in either order.
from std.testing import assert_equal

from mjdi import Container, Injectable, InjectableLifecycle, Inject, Registry
from mjdi.provider import provider_scope


struct Config(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


struct Tracked(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        # The trace records the release; the marker itself is asserted
        # through trace events, not stdout.
        pass

    def label(self) -> String:
        return self.config.value().label


# Newest-registered service (released first on close).
struct Top(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]
    var dep: Inject[Tracked]

    def __init__(out self):
        self.config = Inject[Config]()
        self.dep = Inject[Tracked]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.dep = copy.dep.cloned()

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        pass


def main() raises:
    # --- 1+2+3: release order, idempotent repeat, post-close resolution ---
    comptime reg = (
        Registry()
        .register_value[Config]()
        .register[Tracked, provider_scope.singleton]()
        .register[Top, provider_scope.singleton]()
    )
    var app = Container[type_of(reg), True]()
    app.set_value[Config](Config("c1"))
    _ = app.resolve[Top]()
    var releases_before = 0
    for i in range(app.trace_count()):
        if app.trace_event(i).find("pre-destruct:") != -1:
            releases_before += 1
    assert_equal(releases_before, 0, "no releases before close")

    app.close()
    # Release order is reverse registration order: Top (newest) first.
    # The trace opens with the construction events, so locate the first
    # pre-destruct event and assert the release sequence from there.
    var first_release = -1
    for i in range(app.trace_count()):
        if app.trace_event(i).find("pre-destruct:") != -1:
            first_release = i
            break
    assert_equal(first_release != -1, True, "close records pre-destruct events")
    assert_equal(app.trace_event(first_release).find("pre-destruct: Top") != -1, True,
        "close releases the newest-registered cached instance first")
    assert_equal(app.trace_event(first_release + 1).find("pre-destruct: Tracked") != -1, True,
        "close releases the older cached instance second")
    assert_equal(app.trace_event(first_release + 2).find("container-close") != -1, True,
        "close records the container-close event last")

    # Idempotent repeat: nothing new is released, nothing double-destroyed.
    # (A repeated close still records the container-close observability
    # event, but zero pre-destruct events — no cached instance existed.)
    var releases_after_first = 0
    for i in range(app.trace_count()):
        if app.trace_event(i).find("pre-destruct:") != -1:
            releases_after_first += 1
    app.close()
    app.close()
    var releases_after_repeat = 0
    for i in range(app.trace_count()):
        if app.trace_event(i).find("pre-destruct:") != -1:
            releases_after_repeat += 1
    assert_equal(releases_after_repeat, releases_after_first,
        "repeated close() releases nothing (no double destruction)")

    # Post-close resolution re-constructs (valid, non-terminal release).
    app.set_value[Config](Config("c2"))
    var rewired = app.resolve[Top]()
    assert_equal(
        rewired.dep.value().label(),
        "c2",
        "resolution after close re-constructs with current values",
    )
    assert_equal(app.was_closed(), True, "was_closed stays True after re-construction")

    # --- 4: value slots survive close ---
    comptime vreg = Registry().register_value[Config]()
    var vapp = Container[type_of(vreg)]()
    vapp.set_value[Config](Config("kept"))
    vapp.close()
    assert_equal(vapp.has_value[Config](), True, "value slots survive close()")
    assert_equal(vapp.missing_value_count(), 0, "the surviving value is still set")

    # --- 5: was_closed transitions exactly at the first close ---
    comptime wreg = Registry().register_value[Config]()
    var wapp = Container[type_of(wreg)]()
    assert_equal(wapp.was_closed(), False, "fresh container is not closed")
    wapp.close()
    assert_equal(wapp.was_closed(), True, "close() flips was_closed")

    # --- 6: consumer copies are independent of the canonical instance ---
    comptime ireg = (
        Registry()
        .register_value[Config]()
        .register[Tracked, provider_scope.singleton]()
    )
    var iapp = Container[type_of(ireg)]()
    iapp.set_value[Config](Config("owned"))
    var active = iapp.resolve[Tracked]()
    iapp.close()
    assert_equal(active.label(), "owned",
        "a consumer copy held across close() is unaffected by the release")
    iapp.set_value[Config](Config("fresh"))
    assert_equal(
        iapp.resolve[Tracked]().label(),
        "fresh",
        "the container re-constructs a fresh canonical instance after close",
    )

    # --- 7: close with nothing cached is a no-op that still marks closed ---
    comptime nreg = Registry().register_value[Config]()
    var napp = Container[type_of(nreg)]()
    napp.set_value[Config](Config("cfg"))
    napp.close()
    assert_equal(napp.was_closed(), True, "closing an empty cache still marks closed")
    if napp.stats_report().find("releases=0") == -1:
        raise Error("closing with nothing cached must not count any release")

    # --- 8: scopes are independent release owners ---
    comptime sreg = (
        Registry()
        .register_value[Config]()
        .register[Tracked, provider_scope.scoped]()
        .register[Top, provider_scope.scoped]()
    )
    var sapp = Container[type_of(sreg), True]()
    sapp.set_value[Config](Config("shared"))
    var scope = sapp.create_scope()
    _ = scope.resolve[Tracked]()
    _ = scope.resolve[Top]()

    # Scope close releases exactly the scope's own cached instances (both),
    # newest first; the container's caches are untouched.
    scope.close_scope()
    var scope_closed_events = 0
    var scope_top_index = -1
    var scope_tracked_index = -1
    for i in range(scope.trace_count()):
        var event = scope.trace_event(i)
        if event.find("pre-destruct:") != -1:
            scope_closed_events += 1
            if event.find("Top") != -1:
                scope_top_index = i
            if event.find("Tracked") != -1:
                scope_tracked_index = i
    assert_equal(scope_closed_events, 2, "scope close released exactly its own two cached instances")
    assert_equal(scope_top_index != -1 and scope_tracked_index != -1 and scope_top_index < scope_tracked_index,
        True, "scope releases in reverse registration order (Top before Tracked)")
    assert_equal(scope.trace_event(scope.trace_count() - 1).find("scope-close") != -1,
        True, "scope close records the scope-close event")

    # The container still holds nothing cached (both were scope-owned);
    # closing it releases nothing and does not touch scopes.
    var container_events_before = sapp.trace_count()
    sapp.close()
    assert_equal(sapp.trace_count() - container_events_before, 1,
        "container close with empty caches records only the close event")
    assert_equal(sapp.trace_event(container_events_before).find("container-close") != -1,
        True, "the container-close event is the only recorded event")
    assert_equal(sapp.was_closed(), True, "container marked closed independently")

    # Repeated scope close is idempotent too (zero new pre-destruct events;
    # a repeated close_scope only records the scope-close event).
    var scope_releases_before = 0
    for i in range(scope.trace_count()):
        if scope.trace_event(i).find("pre-destruct:") != -1:
            scope_releases_before += 1
    scope.close_scope()
    scope.close_scope()
    var scope_releases_after = 0
    for i in range(scope.trace_count()):
        if scope.trace_event(i).find("pre-destruct:") != -1:
            scope_releases_after += 1
    assert_equal(scope_releases_after, scope_releases_before,
        "repeated close_scope() releases nothing (no double destruction)")

    # Both may be closed in either order: a scope created after the
    # container was closed still works (value slots survive close) and is
    # closed independently.
    var scope2 = sapp.create_scope()
    _ = scope2.resolve[Tracked]()
    sapp.close()
    scope2.close_scope()
    assert_equal(scope2.trace_event(scope2.trace_count() - 1).find("scope-close") != -1,
        True, "a scope may be closed after its container was closed")

    print("PASS test_close_semantics")
