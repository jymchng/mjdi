# P2-01/P2-02 negative: a qualified dependency with no matching keyed
# registration (MJDI-E021).
from mjdi import Container, Inject, Injectable, Registry

struct Database(Injectable):
    def __init__(out self):
        pass

struct PrimaryKey: pass

struct Consumer(Injectable):
    var db: Inject[Database, PrimaryKey]

    def __init__(out self):
        self.db = Inject[Database, PrimaryKey]()

comptime reg = (
    Registry()
    .register[Consumer]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    pass
