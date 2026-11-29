# ===----------------------------------------------------------------------=== #
# Example 02: runtime configuration through value providers.
# ===----------------------------------------------------------------------=== #
# Configuration example: `AppConfig` is registered as a value provider —
# the compile-time registry records the provider kind, and the application
# supplies the runtime value with `container.set_value[...]` before
# resolving any consumer.
#

from .app import AppConfig, DatabasePool, FeatureGate, run_demo
