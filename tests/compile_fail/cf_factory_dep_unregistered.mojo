# P2-12 negative: a factory declares a dependency that is not registered
# (MJDI-E027).
from mjdi import Container, Injectable, Registry

struct Clock(Injectable):
    def __init__(out self):
        pass

struct Report(Injectable):
    def __init__(out self):
        pass

def make_report() raises -> Report:
    return Report()

comptime reg = (
    Registry()
    .register_factory_with_deps[Report, make_report, Clock]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    pass
