# EXPECTED COMPILE FAILURE: set_value on a class-provided type
from mjdi import Container, Injectable, Registry

struct ServiceA(Injectable):
    def __init__(out self):
        pass

def main() raises:
    comptime reg = Registry().register[ServiceA]()
    var app = Container[type_of(reg)]()
    app.set_value[ServiceA](ServiceA())
