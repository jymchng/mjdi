# ===----------------------------------------------------------------------=== #
# Example 09: transient lifetimes and state isolation.
# ===----------------------------------------------------------------------=== #
# Transient example: the default lifetime. Every resolution constructs a
# fresh instance, so independent consumers never share per-run state.
#

from .app import BatchRunner, Pipeline, StageState, run_demo
