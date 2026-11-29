# ===----------------------------------------------------------------------=== #
# Example 02: runtime configuration through value providers.
# ===----------------------------------------------------------------------=== #
# Value providers: externally created values injected into services.
#
# `AppConfig` is created by the application (not by mjdi) and handed to the
# container with `set_value`. Consumers declare `Inject[AppConfig]` like any
# other dependency; the container hands them copies of the configured value.
# Value providers are typically configuration, connection strings, or any
# object whose construction belongs to the application rather than the
# graph.
#
# Run from the project root:
#
#     mojo run -I . examples/value_providers/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry


struct AppConfig(Copyable):
    """Application configuration supplied at runtime."""

    var connection_url: String
    var retries: Int

    def __init__(out self, var connection_url: String, retries: Int):
        self.connection_url = connection_url^
        self.retries = retries

    def __init__(out self, *, copy: Self):
        self.connection_url = copy.connection_url
        self.retries = copy.retries


struct DatabasePool(Injectable):
    """Consumer of the configured connection URL."""

    var config: Inject[AppConfig]

    def connection_report(self) -> String:
        ref config = self.config.value()
        return (
            config.connection_url
            + String(" (retries=")
            + String(config.retries)
            + String(")")
        )


struct FeatureGate(Injectable):
    """Another consumer reading a different part of the config."""

    var config: Inject[AppConfig]

    def is_premium_enabled(self) -> Bool:
        ref config = self.config.value()
        return config.retries > 2

    def status(self) -> String:
        if self.is_premium_enabled():
            return String("on")
        return String("off")


def run_demo() raises -> String:
    """Registers a value provider, supplies the value, resolves consumers."""
    comptime app_registry = (
        Registry()
        .register_value[AppConfig]()
        .register[DatabasePool]()
        .register[FeatureGate]()
    )
    var app = Container[type_of(app_registry)]()
    app.set_value[AppConfig](AppConfig("db://prod", 3))

    var pool = app.resolve[DatabasePool]()
    var gate = app.resolve[FeatureGate]()
    return pool.connection_report() + String(" | premium=") + gate.status()


def main() raises:
    print(run_demo())
