# P2-07 negative: resolve[T]() on an assisted service is rejected at
# compile time (MJDI-E026) — the runtime parameter is mandatory.
from mjdi import Container, Injectable, Registry

struct ConnParam(Copyable, Movable, Deinitable):
    var url: String
    def __init__(out self, url: String):
        self.url = url

struct Report(Injectable):
    def __init__(out self):
        pass

def make_report(cfg: ConnParam) raises -> Report:
    return Report()

comptime reg = (
    Registry()
    .register_assisted[Report, ConnParam, make_report]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    var r = app.resolve[Report]()
    pass
