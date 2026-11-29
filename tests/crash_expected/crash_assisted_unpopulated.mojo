# P2-07 crash-expected: reading an Assisted[P] field that was never
# populated aborts with the MJDI-A002 diagnostic.
from mjdi import Assisted, Container, Injectable, Registry

struct ConnParam(Copyable, Movable, Deinitable):
    var url: String
    def __init__(out self, url: String):
        self.url = url

struct Holder(Injectable):
    var connection: Assisted[ConnParam]

    def __init__(out self):
        # default construction leaves the Assisted field unpopulated
        self.connection = Assisted[ConnParam]()

    def url(self) -> String:
        return self.connection.value().url

comptime reg = Registry().register[Holder]()

def main() raises:
    var app = Container[type_of(reg)]()
    var holder = app.resolve[Holder]()
    print(holder.url())
