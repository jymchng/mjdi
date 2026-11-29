# P2-01 negative: unkeyed resolution of a keyed-only abstraction is
# rejected at compile time — the message lists the keyed registrations
# (MJDI-E007 with the keyed hint).
from mjdi import Container, Inject, Injectable, Registry

struct Database(Injectable):
    def __init__(out self):
        pass

struct PrimaryKey: pass

struct Consumer(Injectable):
    var db: Inject[Database]

    def __init__(out self):
        self.db = Inject[Database]()

comptime reg = (
    Registry()
    .register_keyed[Database, PrimaryKey]()
    .register[Consumer]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    pass
