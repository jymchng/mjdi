# ===----------------------------------------------------------------------=== #
# Example 01: basic automatic wiring.
# ===----------------------------------------------------------------------=== #
# The smallest useful mjdi application.
#
# `GreetingService` depends on `MessageRenderer` through an `Inject[T]`
# field. Both are registered as class providers at compile time; the
# container wires the chain automatically when `GreetingService` is
# resolved. Missing providers would be rejected before any application
# code runs (see tests/test_dependency_graph.mojo for the failing case).
#
# Run from the project root:
#
#     mojo run -I . examples/basic_wiring/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry


struct MessageRenderer(Injectable):
    """Formats the greeting text (the innermost service)."""

    def render(self, name: String) -> String:
        return String("Hello, ") + name + String("!")


struct GreetingService(Injectable):
    """The application entry-point service; mjdi injects the renderer."""

    var renderer: Inject[MessageRenderer]

    def greet(self, name: String) -> String:
        return self.renderer.value().render(name)


def run_demo() raises -> String:
    """Builds the registry, resolves the service, returns the report."""
    comptime app_registry = (
        Registry()
        .register[MessageRenderer]()
        .register[GreetingService]()
    )
    var app = Container[type_of(app_registry)]()
    var service = app.resolve[GreetingService]()
    return service.greet("Mojo")


def main() raises:
    print(run_demo())
