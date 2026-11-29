# Tests for P2-09: conditional compilation providers. Run:
# mojo run -I . tests/test_conditional.mojo

from std.testing import assert_equal, assert_true

from std.sys import CompilationTarget
from mjdi import Container, Injectable, Registry
from mjdi.graph import graph_json


struct PosixClock(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("posix-clock")


struct GenericClock(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("generic-clock")


struct Auditor(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("auditor")


def main() raises:
    # --- platform-conditional registration: the selection happens at
    # compile time through sys.info's CompilationTarget (verified on the
    # release platform), and the SELECTED graph is inspectable. Mojo's
    # conditional composition selects whole code paths, so each branch
    # builds and validates its own registry type.
    comptime on_unix = (
        CompilationTarget.is_linux() or CompilationTarget.is_macos()
    )

    comptime if on_unix:
        comptime selected_reg = (
            Registry()
            .register[PosixClock]()
            .register[Auditor]()
        )
        var app = Container[type_of(selected_reg)]()
        comptime reports_posix = selected_reg.provides[PosixClock]()
        assert_true(reports_posix, "posix clock selected on unix platforms")
        comptime graph = graph_json[type_of(selected_reg)]()
        assert_true(graph.find("PosixClock") >= 0, "selected graph reports the selection")
        assert_true(selected_reg.provides[Auditor](), "unconditional registrations unaffected")
        var clock = app.resolve[PosixClock]()
        assert_equal(String("posix-clock"), clock.name(), "selected provider resolves")
        var auditor = app.resolve[Auditor]()
        assert_equal(String("auditor"), auditor.name(), "unconditional service resolves")
        app.close()
    else:
        comptime selected_reg = (
            Registry()
            .register[GenericClock]()
            .register[Auditor]()
        )
        var app = Container[type_of(selected_reg)]()
        comptime reports_generic = selected_reg.provides[GenericClock]()
        assert_true(reports_generic, "generic clock selected off unix platforms")
        comptime graph = graph_json[type_of(selected_reg)]()
        assert_true(graph.find("GenericClock") >= 0, "selected graph reports the selection")
        assert_true(selected_reg.provides[Auditor](), "unconditional registrations unaffected")
        var clock = app.resolve[GenericClock]()
        assert_equal(String("generic-clock"), clock.name(), "selected provider resolves")
        var auditor = app.resolve[Auditor]()
        assert_equal(String("auditor"), auditor.name(), "unconditional service resolves")
        app.close()

    # --- feature-conditional registration: the same compile-time
    # selection pattern with an application feature flag.
    comptime with_telemetry = True
    comptime if with_telemetry:
        comptime feature_reg = (
            Registry()
            .register[Auditor]()
        )
        assert_true(feature_reg.provides[Auditor](), "feature flag selected the auditor registration")
    else:
        comptime feature_reg = Registry()
        assert_equal(True, feature_reg.node_count() == 0, "feature flag deselected everything")

    # --- conflicting implementations cannot be co-selected: the
    # duplicate-provider rule rejects registering both clocks in one
    # registry (pinned by tests/compile_fail/cf_duplicate_registration),
    # so only one branch is ever live.

    print("PASS test_conditional")
