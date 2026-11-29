# ===----------------------------------------------------------------------=== #
# Example 06: request-scoped lifetimes with create_scope().
# ===----------------------------------------------------------------------=== #
# Scoped lifetimes: one canonical instance per unit of work.
#
# `RequestContext` and `SessionHandler` are registered with
# `provider_scope.scoped`. They can only be resolved through a `Scope`
# opened with `container.create_scope()` — resolving them directly from the
# container is rejected at resolution time with a clear diagnostic.
#
# Lifetime semantics demonstrated below:
#
# - each scope copies the container's value slots at creation time, so the
#   request id is fixed per request;
# - within one scope, repeated resolutions receive the same cached
#   construction;
# - different scopes are independent (two requests never share state);
# - `close_scope()` releases the scope's cached instances; after
#   re-configuring the scope, the next resolution constructs anew (value
#   slots survive close; lifecycle caches do not).
#
# Run from the project root:
#
#     mojo run -I . examples/scoped_sessions/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope


struct RequestId(Copyable):
    """Per-request configuration supplied through a value provider."""

    var tag: String

    def __init__(out self, var tag: String):
        self.tag = tag^

    def __init__(out self, *, copy: Self):
        self.tag = copy.tag


struct RequestContext(Injectable, Copyable):
    """Scoped identity of the current unit of work."""

    var id: Inject[RequestId]

    def __init__(out self):
        self.id = Inject[RequestId]()

    def __init__(out self, *, copy: Self):
        self.id = copy.id.cloned()

    def label(self) -> String:
        return String("session[") + self.id.value().tag + String("]")


struct SessionHandler(Injectable, Copyable):
    """Scoped handler consuming the scoped request context."""

    var context: Inject[RequestContext]

    def __init__(out self):
        self.context = Inject[RequestContext]()

    def __init__(out self, *, copy: Self):
        self.context = copy.context.cloned()

    def welcome(self) -> String:
        return self.context.value().label() + String(" ready")


def run_demo() raises -> String:
    """Runs two independent request scopes against one container."""
    comptime app_registry = (
        Registry()
        .register_value[RequestId]()
        .register[RequestContext, provider_scope.scoped]()
        .register[SessionHandler, provider_scope.scoped]()
    )
    var app = Container[type_of(app_registry)]()

    # Request A: its scope snapshot the request id at creation time.
    app.set_value[RequestId](RequestId("req-1"))
    var scope_a = app.create_scope()
    var a1 = scope_a.resolve[SessionHandler]().welcome()

    # Request B starts with a newer id; scope A is unaffected by it.
    app.set_value[RequestId](RequestId("req-2"))
    var scope_b = app.create_scope()
    var b1 = scope_b.resolve[SessionHandler]().welcome()

    # Resolving in scope A again returns the cached construction.
    var a2 = scope_a.resolve[SessionHandler]().welcome()

    # Closing scope B releases its caches; after re-configuring the scope,
    # the next resolution constructs with the new value.
    scope_b.close_scope()
    scope_b.set_value[RequestId](RequestId("req-3"))
    var b2 = scope_b.resolve[SessionHandler]().welcome()

    return a1 + String(" | ") + b1 + String(" | ") + a2 + String(" | ") + b2


def main() raises:
    print(run_demo())
