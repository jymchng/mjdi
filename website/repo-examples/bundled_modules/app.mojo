# Registry bundles (P2-08): reusable registry fragments composed over
# any base, plus declared factory dependencies (P2-12).

from mjdi import Container, Injectable, Registry
from mjdi.provider import ClassProvider, provider_scope
from mjdi.registry import (
    ProviderChain,
    ProviderRegistry,
    RuntimeChain,
    add_provider,
)


struct Logger(Injectable, Copyable):
    def __init__(out self):
        pass

    def log(self) -> String:
        return "log"


struct Clock(Injectable, Copyable):
    def __init__(out self):
        pass

    def now(self) -> String:
        return "t0"


struct Reporter(Injectable, Copyable):
    def __init__(out self):
        pass

    def report(self) -> String:
        return "report"


# Reusable bundles: each extends an arbitrary base registry.
def with_logging[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Logger, provider_scope.transient], R]:
    return add_provider[ClassProvider[Logger, provider_scope.transient], R]()


def with_clock[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Clock, provider_scope.transient], R]:
    return add_provider[ClassProvider[Clock, provider_scope.transient], R]()


def make_reporter() raises -> Reporter:
    return Reporter()


def run_demo() raises -> String:
    # Compose bundles over the plain base: composition order is the
    # registration order the graph reports.
    comptime app_registry = (
        with_logging(with_clock(Registry()))
        .register_factory_with_deps[Reporter, make_reporter, Clock, Logger]()
    )

    var app = Container[type_of(app_registry)]()
    var logger = app.resolve[Logger]()
    var clock = app.resolve[Clock]()
    var reporter = app.resolve[Reporter]()
    var out = logger.log() + " | " + clock.now() + " | " + reporter.report()
    app.close()
    return out


def main() raises:
    print(run_demo())
