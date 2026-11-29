# ===----------------------------------------------------------------------=== #
# Template: standard application composition root.
# ===----------------------------------------------------------------------=== #
# The canonical starting point for a mjdi application: a value-provided
# configuration, a singleton shared dependency, a transient worker
# service, a lifecycle-aware cache, and an explicit shutdown through
# `Container.close()`.
#
# Copy this directory as your application skeleton:
#
#     your_app/
#       app.mojo      <- this file: services + composition root
#       README.md     <- structure, build, and run instructions
#
# Run from the project root (or copy `mjdi/` next to your app):
#
#     mojo run -I . templates/standard_app/app.mojo
#
# The application is self-testing: every assertion below must hold.

from std.testing import assert_true

from mjdi import (
    Scope,
    Container,
    Inject,
    Injectable,
    InjectableLifecycle,
    Registry,
    with_scope,
)
from mjdi.provider import provider_scope


# --- application configuration (runtime values) ---

struct AppConfig(Copyable):
    """Application configuration supplied at startup (a value provider)."""

    var name: String
    var retries: Int

    def __init__(out self, var name: String, var retries: Int):
        self.name = name^
        self.retries = retries

    def __init__(out self, *, copy: Self):
        self.name = copy.name
        self.retries = copy.retries


# --- services ---

struct Logger(Injectable, Copyable):
    """A shared singleton logger."""

    var config: Inject[AppConfig]

    def __init__(out self):
        self.config = Inject[AppConfig]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def info(self, message: String) -> String:
        return String("[") + self.config.value().name + String("] ") + message


struct Worker(Injectable):
    """A transient worker: a fresh instance per resolution."""

    var logger: Inject[Logger]

    def __init__(out self):
        self.logger = Inject[Logger]()

    def run(self, payload: String) -> String:
        return self.logger.value().info(String("processed ") + payload)


struct JobCache(Injectable, Copyable, InjectableLifecycle):
    """A lifecycle-aware cache: warmed after wiring, flushed at shutdown."""

    var config: Inject[AppConfig]
    var warmed: Bool

    def __init__(out self):
        self.config = Inject[AppConfig]()
        self.warmed = False

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.warmed = copy.warmed

    def post_construct(mut self) raises:
        # Every Inject field is resolved by now: warming can read them.
        self.warmed = self.config.value().retries > 0

    def pre_destruct(mut self):
        print("shutdown: job cache flushed")


# --- the composition root: the compile-time registry ---

comptime app_registry = (
    Registry()
    .register_value[AppConfig]()
    .register[Logger, provider_scope.singleton]()
    .register[Worker]()
    .register[JobCache, provider_scope.singleton]()
)


def handle_request(mut scope: Scope[type_of(app_registry)]) raises -> String:
    """One unit of work, isolated by the `with_scope` guard."""
    return scope.resolve[Worker]().run("request-42")


def main() raises:
    # Startup: construct the container (the graph is validated here),
    # then validate runtime preconditions BEFORE doing application work.
    var app = Container[type_of(app_registry)]()
    app.set_value[AppConfig](AppConfig("standard", 2))
    var verdict = app.validate_runtime()
    if not verdict.valid:
        print(verdict.report)
        raise Error("startup validation failed")
    print("startup: runtime validation passed")

    # Application work: a transient worker through an isolated scope.
    var result = with_scope(app, handle_request)
    print(result)

    # The singleton cache was warmed by its lifecycle hook.
    assert_true(app.resolve[JobCache]().warmed, "post_construct warmed the cache")

    # Shutdown: release cached instances (pre_destruct fires).
    app.close()
    print("shutdown: container closed")

    print("PASS templates/standard_app")
