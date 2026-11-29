# Per-example tests for examples/basic_wiring: golden demo output plus
# direct exercises of every struct declared in the example module.
from std.testing import assert_equal

from examples.basic_wiring.app import GreetingService, MessageRenderer, run_demo

from mjdi import Container, Registry


def main() raises:
    # MessageRenderer is standalone: no dependencies, direct construction.
    var renderer = MessageRenderer()
    assert_equal(renderer.render("Mojo"), "Hello, Mojo!", "render formats the greeting")
    assert_equal(renderer.render("mjdi"), "Hello, mjdi!", "render uses the given name")

    # GreetingService wired through its own registry: the renderer is
    # injected into the Inject field automatically.
    comptime reg = (
        Registry()
        .register[MessageRenderer]()
        .register[GreetingService]()
    )
    var app = Container[type_of(reg)]()
    var service = app.resolve[GreetingService]()
    assert_equal(service.greet("world"), "Hello, world!", "injected renderer used")

    # Golden end-to-end output of the example application.
    assert_equal(run_demo(), "Hello, Mojo!", "run_demo golden output")

    print("PASS test_example_basic_wiring")
