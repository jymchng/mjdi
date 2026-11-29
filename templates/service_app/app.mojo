# ===----------------------------------------------------------------------=== #
# Template: long-running service composition root.
# ===----------------------------------------------------------------------=== #
# The starting point for a daemon-style application built on mjdi: a
# singleton core service constructed once at startup, per-request work in
# isolated scopes (guarded, so a failing request never leaks its scope),
# a lifecycle-aware connection released at shutdown, and re-entrancy
# protection on by default.
#
# Run from the project root:
#
#     mojo run -I . templates/service_app/app.mojo
#
# The application is self-testing: every assertion below must hold.

from std.testing import assert_equal, assert_true

from mjdi import (
    Container,
    Inject,
    Injectable,
    InjectableLifecycle,
    Registry,
    Scope,
    with_scope,
)
from mjdi.provider import provider_scope


struct ServiceConfig(Copyable):
    """Runtime service configuration (a value provider)."""

    var listen: String
    var workers: Int

    def __init__(out self, var listen: String, var workers: Int):
        self.listen = listen^
        self.workers = workers

    def __init__(out self, *, copy: Self):
        self.listen = copy.listen
        self.workers = copy.workers


struct Connection(Injectable, Copyable, InjectableLifecycle):
    """A singleton connection with lifecycle hooks: checked after wiring,
    closed at shutdown."""

    var config: Inject[ServiceConfig]

    var healthy: Bool

    def __init__(out self):
        self.config = Inject[ServiceConfig]()
        self.healthy = False

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.healthy = copy.healthy

    def post_construct(mut self) raises:
        # Wiring finished: read the config and complete the handshake.
        self.healthy = self.config.value().workers > 0

    def pre_destruct(mut self):
        print("shutdown: connection closed")


struct RequestScope(Injectable, Copyable):
    """Per-request state (a scoped service)."""

    var config: Inject[ServiceConfig]

    var request_id: Int

    def __init__(out self):
        self.config = Inject[ServiceConfig]()
        self.request_id = 0

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.request_id = copy.request_id

    def begin(self, request_id: Int) -> String:
        return String("request[") + String(request_id) + String("] accepted on ") + self.config.value().listen


struct Handler(Injectable):
    """A transient request handler.

    Only per-request state is scoped; the long-lived connection is a
    container-owned singleton resolved once at startup (a singleton
    resolved *through* a scope caches in that scope — see
    docs/scopes-and-lifetimes.md — so steady-state shared services are
    resolved from the container, which is what this template does)."""

    var request_scope: Inject[RequestScope]

    def __init__(out self):
        self.request_scope = Inject[RequestScope]()

    def handle(self, request_id: Int) -> String:
        return self.request_scope.value().begin(request_id)


comptime service_registry = (
    Registry()
    .register_value[ServiceConfig]()
    .register[Connection, provider_scope.singleton]()
    .register[RequestScope, provider_scope.scoped]()
    .register[Handler]()
)


def serve_request(mut scope: Scope[type_of(service_registry)]) raises -> String:
    """Serves one request inside its isolated (guarded) scope."""
    return scope.resolve[Handler]().handle(7)


def serve_failing_request(mut scope: Scope[type_of(service_registry)]) raises -> String:
    """A request whose handler fails: the scope still closes (error path)."""
    _ = scope.resolve[Handler]()
    raise Error("request 8 failed")


def main() raises:
    # Startup: graph validation at construction, runtime validation of
    # values, then a health check driven by the lifecycle hook.
    var app = Container[type_of(service_registry)]()
    app.set_value[ServiceConfig](ServiceConfig("0.0.0.0:8080", 4))
    var verdict = app.validate_runtime()
    if not verdict.valid:
        print(verdict.report)
        raise Error("startup validation failed")

    assert_true(app.resolve[Connection]().healthy, "post_construct completed the handshake")
    print("startup: connection healthy")

    # Serving: each request gets an isolated scope; the singleton
    # connection is shared, the scoped request state is per request.
    var first = with_scope(app, serve_request)
    print(first)
    assert_equal(
        first,
        "request[7] accepted on 0.0.0.0:8080",
        "the request was served with per-request scoped state",
    )

    # A failing request: its scope closes on the error path, the error
    # propagates, and the next request serves normally.
    var failed = False
    try:
        _ = with_scope(app, serve_failing_request)
    except e:
        failed = String(e) == "request 8 failed"
    assert_true(failed, "the failing request propagated after scope cleanup")
    print("serving: failing request isolated (scope closed on the error path)")

    var second = with_scope(app, serve_request)
    assert_true(second.find("request[7]") >= 0, "the next request serves normally")
    print("serving: next request served")

    # Shutdown: the connection's pre_destruct closes it (the startup-owned
    # canonical instance — per-request scopes never cached it).
    app.close()
    print("shutdown: service container closed")

    print("PASS templates/service_app")
