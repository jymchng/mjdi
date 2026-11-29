# Per-example tests for examples/scope_hierarchy: golden demo output
# plus direct exercises of every struct declared in the example module.
from std.testing import assert_equal

from examples.scope_hierarchy.app import Cache, Session, run_demo

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    # Session constructs directly with a label.
    var session = Session("direct")
    assert_equal(session.label(), "direct", "direct session")

    # Cache constructs directly.
    var cache = Cache()
    assert_equal(cache.name(), "cache", "direct cache")

    # Named scopes report their name and close independently.
    comptime reg = (
        Registry()
        .register[Session, provider_scope.scoped]()
        .register[Cache, provider_scope.singleton]()
    )
    var app = Container[type_of(reg)]()
    var scope = app.create_scope("probe")
    assert_equal(scope.scope_name(), "probe", "named scope")
    var resolved = scope.resolve[Session]()
    assert_equal(resolved.label(), "session", "scoped session")
    scope.close_scope()
    app.close()

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "scope:request-42\nsession:session\nchild session:session\nchild resolves after parent close: cache",
        "run_demo golden output",
    )

    print("PASS test_example_scope_hierarchy")
