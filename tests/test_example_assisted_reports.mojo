# Per-example tests for examples/assisted_reports: golden demo output
# plus direct exercises of every struct declared in the example module.
from std.testing import assert_equal

from examples.assisted_reports.app import (
    Clock,
    ConnParam,
    DailyReport,
    ReportRepository,
    make_daily,
    run_demo,
)

from mjdi import Container, Registry


def main() raises:
    # Standalone services construct directly.
    var repo = ReportRepository()
    assert_equal(repo.fetch(), "rows", "repository fetch")
    var clock = Clock()
    assert_equal(clock.now(), "t1", "clock now")

    # The runtime parameter is a plain value.
    var cfg = ConnParam("sqlite://x")
    assert_equal(cfg.url, "sqlite://x", "connection parameter")

    # The assisted factory constructs the report with the parameter; the
    # Assisted field is populated by the factory itself. The Inject
    # fields are populated ONLY by the container (the MJDI-A001
    # discipline), so the direct instance is checked for its populated
    # parameter — rendering happens through the container path below.
    var direct = make_daily(ConnParam("direct://y"))
    assert_equal(
        direct.connection.value().url, "direct://y", "assisted parameter set by the factory"
    )

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "t1:rows@postgres://prod", "run_demo golden output")

    print("PASS test_example_assisted_reports")
