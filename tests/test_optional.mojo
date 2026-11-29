# Tests for P2-04: optional dependencies. Run:
# mojo run -I . tests/test_optional.mojo

from std.testing import assert_equal, assert_true

from mjdi import Container, Inject, Injectable, Keyed, OptionalInject, Registry
from mjdi.provider import provider_kind


struct Telemetry(Injectable, Copyable):
    var _sink: String
    def __init__(out self):
        self._sink = String("default")
    def __init__(out self, sink: String):
        self._sink = sink
    def sink(self) -> String:
        return self._sink


struct TelemetryKey: pass


struct UserService(Injectable):
    var telemetry: OptionalInject[Telemetry]

    def __init__(out self):
        self.telemetry = OptionalInject[Telemetry]()

    def status(self) -> String:
        if self.telemetry.present():
            return "telemetry:" + self.telemetry.value().sink()
        return "telemetry:off"


struct KeyedConsumer(Injectable):
    var telemetry: OptionalInject[Telemetry, TelemetryKey]

    def __init__(out self):
        self.telemetry = OptionalInject[Telemetry, TelemetryKey]()

    def status(self) -> String:
        if self.telemetry.present():
            return "keyed:" + self.telemetry.value().sink()
        return "keyed:off"


struct FailingTelemetry(Injectable, Copyable):
    def __init__(out self):
        pass


struct FailingConsumer(Injectable):
    var telemetry: OptionalInject[FailingTelemetry]

    def __init__(out self):
        self.telemetry = OptionalInject[FailingTelemetry]()


def make_failing() raises -> FailingTelemetry:
    raise Error("telemetry construction failed")


def main() raises:
    # --- rule 1: a missing optional provider yields an explicit None
    comptime absent_reg = (
        Registry()
        .register[UserService]()
    )
    var app = Container[type_of(absent_reg)]()
    var user = app.resolve[UserService]()
    assert_equal(String("telemetry:off"), user.status(), "absent optional yields None")
    assert_true(not user.telemetry.present(), "present() is False when absent")
    app.close()

    # --- a present optional resolves through its ordinary provider
    comptime present_reg = (
        Registry()
        .register_value[Telemetry]()
        .register[UserService]()
    )
    var papp = Container[type_of(present_reg)]()
    papp.set_value[Telemetry](Telemetry("otel"))
    var puser = papp.resolve[UserService]()
    assert_equal(String("telemetry:otel"), puser.status(), "present optional resolves")
    assert_true(puser.telemetry.present(), "present() is True when resolved")
    papp.close()

    # --- a missing REQUIRED provider still fails (compile time) —
    # OptionalInject never weakens Inject; that behavior is pinned by
    # tests/compile_fail/cf_missing_provider.mojo.

    # --- rule 3: construction failures propagate unchanged
    comptime failing_reg = (
        Registry()
        .register_factory[FailingTelemetry, make_failing]()
        .register[FailingConsumer]()
    )
    var fapp = Container[type_of(failing_reg)]()
    var propagated = False
    try:
        var failing = fapp.resolve[FailingConsumer]()
        _ = failing
    except e:
        propagated = String(e).find("telemetry construction failed") >= 0
    assert_true(propagated, "optional construction failure propagates")
    fapp.close()

    # --- keyed optional: absent keyed registration yields None
    comptime keyed_absent_reg = (
        Registry()
        .register[KeyedConsumer]()
    )
    var kapp = Container[type_of(keyed_absent_reg)]()
    var kconsumer = kapp.resolve[KeyedConsumer]()
    assert_equal(String("keyed:off"), kconsumer.status(), "absent keyed optional yields None")
    kapp.close()

    # --- keyed optional: present keyed registration resolves
    comptime keyed_present_reg = (
        Registry()
        .register_keyed_value[Telemetry, TelemetryKey]()
        .register[KeyedConsumer]()
    )
    var kpapp = Container[type_of(keyed_present_reg)]()
    kpapp.set_value[Keyed[Telemetry, TelemetryKey]](
        Keyed[Telemetry, TelemetryKey](Telemetry("kotel"))
    )
    var kpconsumer = kpapp.resolve[KeyedConsumer]()
    assert_equal(String("keyed:kotel"), kpconsumer.status(), "present keyed optional resolves")
    kpapp.close()

    # --- optional resolution inside a scope answers from the scope's
    # own registry view
    comptime scope_reg = (
        Registry()
        .register[UserService]()
    )
    var sapp = Container[type_of(scope_reg)]()
    var scope = sapp.create_scope()
    var direct = scope.resolve_optional[Telemetry]()
    assert_true(direct is None, "scope resolve_optional yields None when absent")
    scope.close_scope()
    sapp.close()

    print("PASS test_optional")
