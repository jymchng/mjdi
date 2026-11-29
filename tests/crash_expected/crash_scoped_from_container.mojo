# EXPECTED COMPILE FAILURE: resolving a scoped provider from the container
# (accepted at registration, rejected at resolution elaboration)
from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope

struct ScopedService(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass

def main() raises:
    comptime reg = Registry().register[ScopedService, provider_scope.scoped]()
    var app = Container[type_of(reg)]()
    var _ = app.resolve[ScopedService]()
