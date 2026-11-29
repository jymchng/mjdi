# ===----------------------------------------------------------------------=== #
# Example 07: custom construction via an Injectable.create override.
# ===----------------------------------------------------------------------=== #
# Custom construction: overriding the Injectable.create contract.
#
# The default construction path default-constructs the struct and populates
# every `Inject` field. When a service needs derived state that cannot be
# expressed as plain fields — here `HttpGateway` clamps the configured retry
# budget — it overrides `create` and uses the `DependencyResolver` directly:
#
#     @staticmethod
#     def create[R: DependencyResolver](mut r: R) raises -> Self:
#         var instance = Self()
#         instance.config = Inject[RetryConfig](r.resolve[RetryConfig]())
#         instance.effective_attempts = ...
#         return instance^
#
# `create` receives the active resolver, resolves dependencies explicitly,
# and returns a fully built instance. The container calls this method for
# every resolution (transient by default).
#
# Run from the project root:
#
#     mojo run -I . examples/custom_construction/app.mojo
#

from mjdi import Container, DependencyResolver, Injectable, Inject, Registry


struct RetryConfig(Copyable):
    """Retry budget configured by the application."""

    var max_attempts: Int
    var base_delay_ms: Int

    def __init__(out self, max_attempts: Int, base_delay_ms: Int):
        self.max_attempts = max_attempts
        self.base_delay_ms = base_delay_ms

    def __init__(out self, *, copy: Self):
        self.max_attempts = copy.max_attempts
        self.base_delay_ms = copy.base_delay_ms


struct HttpGateway(Injectable):
    """Outbound gateway with a derived, clamped retry budget."""

    var config: Inject[RetryConfig]
    var effective_attempts: Int

    def __init__(out self):
        self.config = Inject[RetryConfig]()
        self.effective_attempts = 0

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        """Custom construction: resolve config, then derive the clamp."""
        var instance = Self()
        instance.config = Inject[RetryConfig](r.resolve[RetryConfig]())
        instance.effective_attempts = instance.config.value().max_attempts
        if instance.effective_attempts > 5:
            instance.effective_attempts = 5
        return instance^

    def attempt_plan(self) -> String:
        ref config = self.config.value()
        return (
            String("attempts=")
            + String(self.effective_attempts)
            + String(" delay=")
            + String(config.base_delay_ms)
        )


def run_demo() raises -> String:
    """Resolves through the custom create path with two configurations."""
    comptime app_registry = (
        Registry()
        .register_value[RetryConfig]()
        .register[HttpGateway]()
    )

    # A generous budget is clamped to the gateway's ceiling (5).
    var tuned_app = Container[type_of(app_registry)]()
    tuned_app.set_value[RetryConfig](RetryConfig(8, 50))
    var clamped = tuned_app.resolve[HttpGateway]().attempt_plan()

    # A modest budget passes through unchanged.
    tuned_app.set_value[RetryConfig](RetryConfig(3, 120))
    var as_configured = tuned_app.resolve[HttpGateway]().attempt_plan()

    return clamped + String(" | ") + as_configured


def main() raises:
    print(run_demo())
