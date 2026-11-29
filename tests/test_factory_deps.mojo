# Tests for P2-12: factory dependency metadata. Run:
# mojo run -I . tests/test_factory_deps.mojo

from std.testing import assert_equal, assert_true

from mjdi import Container, Injectable, Registry
from mjdi.graph import explain_resolution, graph_dot, graph_json
from mjdi.provider import NoDep, is_declared_dep


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass

    def now(self) -> String:
        return String("tick")


struct Logger(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("logger")


struct TimedReport(Injectable, Copyable):
    var _when: String

    def __init__(out self, when: String):
        self._when = when

    def when(self) -> String:
        return self._when


def make_report() raises -> TimedReport:
    return TimedReport("static")


def make_second() raises -> TimedReport:
    return TimedReport("second")


def main() raises:
    # --- the NoDep sentinel and the declared-dep probe
    assert_equal(False, is_declared_dep[NoDep](), "NoDep is the undeclared sentinel")
    assert_equal(True, is_declared_dep[Clock](), "real types are declared deps")

    # --- declared dependencies join graph validation (registered deps)
    comptime reg = (
        Registry()
        .register[Clock]()
        .register[Logger]()
        .register_factory_with_deps[TimedReport, make_report, Clock, Logger]()
    )
    var app = Container[type_of(reg)]()
    var report = app.resolve[TimedReport]()
    assert_equal(String("static"), report.when(), "factory-with-deps resolves")
    app.close()

    # --- declared dependencies render as graph edges (JSON)
    comptime json = graph_json[type_of(reg)]()
    assert_true(json.find("\"declared\"") >= 0, "JSON renders declared-relation edges")
    comptime consumer_edge = json.find("\"consumer\":\"TimedReport\"")
    assert_true(consumer_edge >= 0, "declared edges name the factory service")

    # --- declared dependencies render in DOT (dotted, labeled)
    comptime dot = graph_dot[type_of(reg)]()
    assert_true(dot.find("style=dotted, label=\"declared\"") >= 0, "DOT renders declared edges")

    # --- the explanation names the declared dependency
    comptime explanation = explain_resolution[type_of(reg), TimedReport]()
    assert_true(
        explanation.find("declared factory dependency") >= 0,
        "explain names the declared dependency",
    )

    # --- opaque factories stay opaque: no declared deps, no edges
    comptime opaque_reg = (
        Registry()
        .register[Clock]()
        .register_factory[TimedReport, make_second]()
    )
    comptime opaque_json = graph_json[type_of(opaque_reg)]()
    assert_equal(
        -1,
        opaque_json.find("\"relation\":\"declared\""),
        "opaque factories declare no edges",
    )

    print("PASS test_factory_deps")
