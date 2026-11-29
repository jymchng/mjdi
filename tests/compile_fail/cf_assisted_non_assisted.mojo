# P2-07 negative: assisted[T](param) on a service registered as a plain
# provider is rejected at compile time (MJDI-E030) — non-assisted
# construction takes no runtime parameter.
from mjdi import Container, Injectable, Registry

struct ConnParam(Copyable, Movable, Deinitable):
    var url: String
    def __init__(out self, url: String):
        self.url = url

struct Report(Injectable):
    def __init__(out self):
        pass

comptime reg = Registry().register[Report]()

def main() raises:
    var app = Container[type_of(reg)]()
    var r = app.assisted[Report, ConnParam](ConnParam("postgres://prod"))
    pass
