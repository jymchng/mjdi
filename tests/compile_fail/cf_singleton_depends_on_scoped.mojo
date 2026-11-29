# EXPECTED COMPILE FAILURE: singleton depending on a scoped provider
from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope

struct ScopedDep(Injectable):
    def __init__(out self):
        pass

struct TopService(Injectable):
    var dep: Inject[ScopedDep]
    def __init__(out self):
        self.dep = Inject[ScopedDep]()

def main() raises:
    comptime reg = (
        Registry()
        .register[ScopedDep, provider_scope.scoped]()
        .register[TopService, provider_scope.singleton]()
    )
    var app = Container[type_of(reg)]()
