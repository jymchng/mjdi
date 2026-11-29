# P2-08 negative: a bundle applied twice collides with the
# duplicate-provider rule (MJDI-E004 at container validation).
from mjdi import Container, Injectable, Registry
from mjdi.provider import ClassProvider, provider_scope
from mjdi.registry import add_provider

struct Logger(Injectable):
    def __init__(out self):
        pass

def with_logging[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Logger, provider_scope.transient], R]:
    return add_provider[ClassProvider[Logger, provider_scope.transient], R]()

from mjdi.registry import ProviderChain, ProviderRegistry, RuntimeChain

comptime reg = with_logging(with_logging(Registry()))

def main() raises:
    var app = Container[type_of(reg)]()
    pass
