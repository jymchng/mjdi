# Tests for P2-05: provider decorators. Run:
# mojo run -I . tests/test_decorator.mojo

from std.collections import List
from std.testing import assert_equal

from mjdi import Container, Injectable, Registry
from mjdi.decorator import ProviderDecorator
from mjdi.provider import ProviderContext, provider_scope


struct AuditTrail(Injectable, Copyable, Movable):
    var events: List[String]

    def __init__(out self):
        self.events = List[String]()

    def note(mut self, label: String) -> None:
        self.events.append(label)

    def count(self) -> Int:
        return len(self.events)


def fresh_audit() raises -> AuditTrail:
    return AuditTrail()


@inline(.always)
def record[C: ProviderContext](mut c: C, label: String) raises -> None:
    """The stateful-sink pattern for decorators (copy-modify-write):
    resolve the audit singleton, append the event, and cache the updated
    instance back — the singleton cache is the container's mutable
    state, so the event survives the resolution that produced it."""
    var audit = c.resolve[AuditTrail]()
    audit.note(label)
    c.cache_singleton[AuditTrail](audit^)


struct RecordingDecorator(ProviderDecorator):
    """Routes hook events into a registered AuditTrail singleton through
    the copy-modify-write pattern — decorators carry no state of their
    own (P2-05's design rule; see docs/provider-decorators.md)."""

    @staticmethod
    def resolution_started[C: ProviderContext](mut c: C) raises -> None:
        record[C](c, "started")

    @staticmethod
    def resolution_succeeded[C: ProviderContext](mut c: C) raises -> None:
        record[C](c, "succeeded")

    @staticmethod
    def resolution_failed[C: ProviderContext](mut c: C, cause: String) raises -> None:
        record[C](c, "failed:" + cause)


struct Greeter(Injectable, Copyable, Movable):
    def __init__(out self):
        pass

    def greet(self) -> String:
        return String("hello")


def make_greeter() raises -> Greeter:
    return Greeter()


def make_failing() raises -> Greeter:
    raise Error("construction boom")


def main() raises:
    # --- hooks fire around resolution; state routes through a service
    comptime reg = (
        Registry()
        .register_factory[AuditTrail, fresh_audit, provider_scope.singleton]()
        .register_decorated[Greeter, RecordingDecorator]()
    )
    var app = Container[type_of(reg)]()
    var g = app.resolve[Greeter]()
    assert_equal(String("hello"), g.greet(), "decorated provider resolves normally")
    var audit = app.resolve[AuditTrail]()
    assert_equal(2, audit.count(), "started + succeeded recorded")
    app.close()

    # --- singleton cache hits also pass through the decorated supply path
    comptime sreg = (
        Registry()
        .register_factory[AuditTrail, fresh_audit, provider_scope.singleton]()
        .register_decorated[Greeter, RecordingDecorator, provider_scope.singleton]()
    )
    var sapp = Container[type_of(sreg)]()
    var g1 = sapp.resolve[Greeter]()
    var g2 = sapp.resolve[Greeter]()
    _ = g1
    _ = g2
    var saudit = sapp.resolve[AuditTrail]()
    assert_equal(4, saudit.count(), "cache hits still fire the hooks (documented)")
    sapp.close()

    # --- failure propagation: the hook observes the failure, the error
    # still raises with its message preserved verbatim.
    comptime freg = (
        Registry()
        .register_factory[AuditTrail, fresh_audit, provider_scope.singleton]()
        .register_decorated_factory[Greeter, make_failing, RecordingDecorator]()
    )
    var fapp = Container[type_of(freg)]()
    var saw_cause = False
    try:
        var failing = fapp.resolve[Greeter]()
        _ = failing
    except e:
        saw_cause = String(e).find("construction boom") >= 0
    assert_equal(True, saw_cause, "decorated factory failure propagates verbatim")
    var faudit = fapp.resolve[AuditTrail]()
    assert_equal(2, faudit.count(), "started + failed recorded around the failure")
    fapp.close()

    print("PASS test_decorator")
