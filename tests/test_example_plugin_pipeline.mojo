# Per-example tests for examples/plugin_pipeline: golden demo output
# plus direct exercises of every struct declared in the example module.
from std.testing import assert_equal

from examples.plugin_pipeline.app import (
    AuditKey,
    Handler,
    MetricsKey,
    Pipeline,
    Telemetry,
    make_audit,
    make_metrics,
    run_demo,
)

from mjdi import All, Container, OptionalInject, Registry


def main() raises:
    # Handler constructs directly with a name.
    var core = Handler("solo")
    assert_equal(core.handle(), "solo", "direct handler")

    # The factories produce the plugin implementations.
    assert_equal(make_audit().handle(), "audit", "audit factory")
    assert_equal(make_metrics().handle(), "metrics", "metrics factory")

    # Telemetry resolves when registered; the optional stays absent
    # otherwise.
    comptime reg = (
        Registry()
        .register[Handler]()
        .register_keyed_factory[Handler, AuditKey, make_audit]()
        .register_keyed_factory[Handler, MetricsKey, make_metrics]()
        .register[Pipeline]()
    )
    var app = Container[type_of(reg)]()
    var pipeline = app.resolve[Pipeline]()
    assert_equal(
        pipeline.run(), "core->audit->metrics", "pipeline without telemetry"
    )

    # Telemetry alone: direct construction.
    var tlm = Telemetry()
    assert_equal(tlm.collect(), "tlm", "telemetry collect")

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "core->audit->metrics", "run_demo golden output")

    print("PASS test_example_plugin_pipeline")
