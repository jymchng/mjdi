# Per-example tests for examples/transient_pipelines: golden demo output,
# within-instance state persistence, and per-resolution resets.
from std.testing import assert_equal

from examples.transient_pipelines.app import BatchRunner, Pipeline, StageState, run_demo

from mjdi import Container, Registry


def main() raises:
    comptime reg = (
        Registry()
        .register[StageState]()
        .register[Pipeline]()
        .register[BatchRunner]()
    )
    var app = Container[type_of(reg)]()

    # Within one pipeline instance, its injected stage accumulates state.
    var pipeline = app.resolve[Pipeline]()
    assert_equal(pipeline.run("alpha"), "stage:alpha#1", "first run starts the counter")
    assert_equal(pipeline.run("beta"), "stage:beta#2", "second run keeps counting")

    # A new resolution wires a brand-new stage: the counter restarts.
    var fresh = app.resolve[Pipeline]()
    assert_equal(fresh.run("gamma"), "stage:gamma#1", "fresh resolution resets state")

    # A direct resolve of the stage shows the same transient semantics.
    var direct = app.resolve[StageState]()
    assert_equal(direct.record("solo"), "stage:solo#1", "stage resolves fresh")

    # The batch runner holds yet another independent stage.
    var runner = app.resolve[BatchRunner]()
    assert_equal(runner.run_batch(), "stage:a#1+stage:b#2", "batch runner has its own stage")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "stage:alpha#1 | stage:beta#2 | stage:gamma#1 | stage:a#1+stage:b#2",
        "run_demo golden output",
    )

    print("PASS test_example_transient_pipelines")
