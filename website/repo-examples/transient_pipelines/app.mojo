# ===----------------------------------------------------------------------=== #
# Example 09: transient lifetimes and state isolation.
# ===----------------------------------------------------------------------=== #
# Transient lifetimes: fresh instances, isolated state.
#
# `StageState` is registered with the default (transient) scope and carries
# per-run mutable state. The example shows the two sides of transient
# semantics:
#
# - within ONE resolution, the state persists: `Pipeline.run` called twice
#   counts `#1` then `#2`, because the pipeline's `StageState` wrapper holds
#   the instance it was wired with;
# - across resolutions the state resets: a second `resolve[Pipeline]()`
#   wires a brand-new `StageState`, so its first item counts `#1` again.
#
# `BatchRunner` resolves its own `StageState`, independent of every
# pipeline's — no accidental state sharing between consumers.
#
# Run from the project root:
#
#     mojo run -I . examples/transient_pipelines/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry


struct StageState(Injectable):
    """Per-run counter: fresh on every resolution."""

    var processed: Int

    def __init__(out self):
        self.processed = 0

    def record(mut self, item: String) -> String:
        self.processed += 1
        return String("stage:") + item + String("#") + String(self.processed)


struct Pipeline(Injectable):
    """Runs items through its own stage instance."""

    var stage: Inject[StageState]

    def run(mut self, item: String) -> String:
        return self.stage.value().record(item)


struct BatchRunner(Injectable):
    """A second consumer; gets its own, separate stage instance."""

    var stage: Inject[StageState]

    def run_batch(mut self) -> String:
        var first = self.stage.value().record("a")
        var second = self.stage.value().record("b")
        return first + String("+") + second


def run_demo() raises -> String:
    """Contrasts within-resolution stability with per-resolution resets."""
    comptime app_registry = (
        Registry()
        .register[StageState]()
        .register[Pipeline]()
        .register[BatchRunner]()
    )
    var app = Container[type_of(app_registry)]()

    # One pipeline instance: state accumulates across its own runs.
    var pipeline = app.resolve[Pipeline]()
    var run_a = pipeline.run("alpha")
    var run_b = pipeline.run("beta")

    # A new resolution starts from a fresh stage: the counter restarts.
    var fresh_pipeline = app.resolve[Pipeline]()
    var run_c = fresh_pipeline.run("gamma")

    # The batch runner holds yet another independent stage.
    var runner = app.resolve[BatchRunner]()
    var batch = runner.run_batch()

    return run_a + String(" | ") + run_b + String(" | ") + run_c + String(" | ") + batch


def main() raises:
    print(run_demo())
