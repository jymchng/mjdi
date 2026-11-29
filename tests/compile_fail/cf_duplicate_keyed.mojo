# P2-01 negative: the same (service, key) pair registered twice
# (MJDI-E004, keyed spelling).
from mjdi import Container, Injectable, Registry

struct Database(Injectable):
    def __init__(out self):
        pass

struct PrimaryKey: pass

comptime reg = (
    Registry()
    .register_keyed[Database, PrimaryKey]()
    .register_keyed[Database, PrimaryKey]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    pass
