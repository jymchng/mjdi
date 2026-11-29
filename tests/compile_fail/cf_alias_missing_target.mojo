# EXPECTED COMPILE FAILURE: alias whose target is not registered
from mjdi import Container, Injectable, Registry

struct Unregistered:
    def __init__(out self):
        pass

struct Alias(Injectable):
    def __init__(out self):
        pass

def main() raises:
    comptime reg = Registry().register_alias[Alias, Unregistered]()
    var app = Container[type_of(reg)]()
