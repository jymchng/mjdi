# Tests for P2-07: assisted injection. Run:
# mojo run -I . tests/test_assisted.mojo

from std.testing import assert_equal, assert_true

from mjdi import Assisted, Container, Inject, Injectable, Registry


struct ReportRepository(Injectable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return String("repo")


struct ConnParam(Copyable, Movable, Deinitable):
    var url: String

    def __init__(out self, url: String):
        self.url = url


struct ReportService(Injectable):
    var repo: Inject[ReportRepository]
    var connection: ConnParam

    def __init__(out self, var cfg: ConnParam):
        self.repo = Inject[ReportRepository]()
        self.connection = cfg^

    def report(self) -> String:
        return self.repo.value().name() + "@" + self.connection.url


def make_report(cfg: ConnParam) raises -> ReportService:
    # The factory receives ONLY the runtime parameter; mjdi wires the
    # graph dependencies (repo) after construction.
    return ReportService(cfg.copy())


struct AssistedHolder(Injectable):
    var connection: Assisted[ConnParam]

    def __init__(out self, cfg: ConnParam):
        self.connection = Assisted[ConnParam](cfg.copy())

    def url(self) -> String:
        return self.connection.value().url


def make_holder(cfg: ConnParam) raises -> AssistedHolder:
    return AssistedHolder(cfg.copy())


def make_failing(cfg: ConnParam) raises -> ReportService:
    raise Error("assisted factory boom")


def main() raises:
    # --- the runtime parameter flows explicitly into the service
    comptime reg = (
        Registry()
        .register[ReportRepository]()
        .register_assisted[ReportService, ConnParam, make_report]()
    )
    var app = Container[type_of(reg)]()
    var svc = app.assisted[ReportService](ConnParam("postgres://x"))
    assert_equal(
        String("repo@postgres://x"), svc.report(), "graph deps wired + param supplied"
    )

    # --- every call constructs a fresh instance (transient by construction)
    var svc2 = app.assisted[ReportService](ConnParam("postgres://y"))
    assert_equal(String("repo@postgres://y"), svc2.report(), "per-call parameter")

    # --- the Assisted[P] holder wrapper: populated by user construction,
    # read with the abort discipline
    comptime holder_reg = (
        Registry()
        .register_assisted[AssistedHolder, ConnParam, make_holder]()
    )
    var happ = Container[type_of(holder_reg)]()
    var holder = happ.assisted[AssistedHolder](ConnParam("sqlite://z"))
    assert_equal(String("sqlite://z"), holder.url(), "Assisted holder reads the parameter")

    # --- factory failures propagate (MJDI-R004 contract)
    comptime failing_reg = (
        Registry()
        .register[ReportRepository]()
        .register_assisted[ReportService, ConnParam, make_failing]()
    )
    var fapp = Container[type_of(failing_reg)]()
    var propagated = False
    try:
        var bad = fapp.assisted[ReportService](ConnParam("boom://"))
        _ = bad
    except e:
        propagated = String(e).find("assisted factory boom") >= 0
    assert_true(propagated, "assisted factory failure propagates")

    # --- assisted resolution inside a scope wires through the scope
    var scope = app.create_scope()
    var scoped = scope.assisted[ReportService](ConnParam("scope://s"))
    assert_equal(String("repo@scope://s"), scoped.report(), "scope-assisted wiring")
    scope.close_scope()

    app.close()
    happ.close()
    fapp.close()

    print("PASS test_assisted")
