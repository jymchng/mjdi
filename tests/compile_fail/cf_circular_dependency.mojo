# EXPECTED COMPILE FAILURE: circular dependency A -> B -> A
from mjdi import Container, Injectable, Inject, Registry

struct ServiceA(Injectable):
    var other: Inject[ServiceB]
    def __init__(out self):
        self.other = Inject[ServiceB]()

struct ServiceB(Injectable):
    var other: Inject[ServiceA]
    def __init__(out self):
        self.other = Inject[ServiceA]()

def main() raises:
    comptime reg = Registry().register[ServiceA]().register[ServiceB]()
    var app = Container[type_of(reg)]()
