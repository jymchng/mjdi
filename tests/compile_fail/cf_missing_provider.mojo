# EXPECTED COMPILE FAILURE: missing provider
# UserService depends on UnregisteredDep which has no provider.
from mjdi import Container, Injectable, Inject, Registry

struct UnregisteredDep:
    def __init__(out self):
        pass

struct UserService(Injectable):
    var dep: Inject[UnregisteredDep]

    def __init__(out self):
        self.dep = Inject[UnregisteredDep]()

def main() raises:
    comptime reg = Registry().register[UserService]()
    var app = Container[type_of(reg)]()
    var _ = app.resolve[UserService]()
