# Per-example tests for examples/scoped_sessions: golden demo output,
# per-scope caching, scope independence, close_scope behavior, and the
# scoped-from-container rejection.
from std.testing import assert_equal, assert_raises

from examples.scoped_sessions.app import RequestId, RequestContext, SessionHandler, run_demo

from mjdi import Container, Registry
from mjdi.provider import provider_scope


def main() raises:
    comptime reg = (
        Registry()
        .register_value[RequestId]()
        .register[RequestContext, provider_scope.scoped]()
        .register[SessionHandler, provider_scope.scoped]()
    )
    var app = Container[type_of(reg)]()

    # Scoped providers cannot be resolved directly from the container.
    app.set_value[RequestId](RequestId("req-0"))
    with assert_raises(contains="can only be resolved through a Scope"):
        var _ = app.resolve[RequestContext]()
    print("  (scoped from container rejected)")

    # Request A: the scope snapshots the value at creation time.
    app.set_value[RequestId](RequestId("req-1"))
    var scope_a = app.create_scope()
    var context = scope_a.resolve[RequestContext]()
    assert_equal(context.label(), "session[req-1]", "context labels the request")
    assert_equal(
        scope_a.resolve[SessionHandler]().welcome(),
        "session[req-1] ready",
        "scoped services resolve inside a scope",
    )

    # Request B with a newer id: scope A keeps its own snapshot, and both
    # scopes cache their canonical instances independently.
    app.set_value[RequestId](RequestId("req-2"))
    var scope_b = app.create_scope()
    assert_equal(
        scope_b.resolve[SessionHandler]().welcome(),
        "session[req-2] ready",
        "a second scope is independent",
    )
    assert_equal(
        scope_a.resolve[SessionHandler]().welcome(),
        "session[req-1] ready",
        "scope A cached its construction",
    )

    # close_scope releases lifecycle caches; value slots survive, so after
    # re-configuring the scope the next resolve constructs anew.
    scope_b.close_scope()
    scope_b.set_value[RequestId](RequestId("req-3"))
    assert_equal(
        scope_b.resolve[SessionHandler]().welcome(),
        "session[req-3] ready",
        "close_scope released the cached instances",
    )

    # The request id itself is a plain copyable value.
    var id = RequestId("req-4")
    assert_equal(id.tag, "req-4", "request id stores its tag")

    # Golden end-to-end output of the example application.
    assert_equal(
        run_demo(),
        "session[req-1] ready | session[req-2] ready | session[req-1] ready | session[req-3] ready",
        "run_demo golden output",
    )

    print("PASS test_example_scoped_sessions")
