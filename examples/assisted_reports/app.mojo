# Assisted injection + registry bundles + conditional providers
# (P2-07 / P2-08 / P2-09): runtime connection strings for report
# services whose other dependencies stay in the registry.

from mjdi import Assisted, Container, Inject, Injectable, Registry
struct ReportRepository(Injectable, Copyable):
    def __init__(out self):
        pass

    def fetch(self) -> String:
        return "rows"


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass

    def now(self) -> String:
        return "t1"


struct ConnParam(Copyable, Movable, Deinitable):
    var url: String

    def __init__(out self, url: String):
        self.url = url


struct DailyReport(Injectable):
    var repo: Inject[ReportRepository]
    var clock: Inject[Clock]
    var connection: Assisted[ConnParam]

    def __init__(out self, cfg: ConnParam):
        self.repo = Inject[ReportRepository]()
        self.clock = Inject[Clock]()
        self.connection = Assisted[ConnParam](cfg.copy())

    def render(self) -> String:
        return (
            self.clock.value().now()
            + ":"
            + self.repo.value().fetch()
            + "@"
            + self.connection.value().url
        )


def make_daily(cfg: ConnParam) raises -> DailyReport:
    return DailyReport(cfg.copy())


comptime app_registry = (
    Registry()
    .register[ReportRepository]()
    .register[Clock]()
    .register_assisted[DailyReport, ConnParam, make_daily]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()
    var report = app.assisted[DailyReport](ConnParam("postgres://prod"))
    var out = report.render()
    app.close()
    return out


def main() raises:
    print(run_demo())
