# P2-01 negative: DefaultKey is reserved for unkeyed registrations
# (MJDI-E023).
from mjdi import Container, DefaultKey, Injectable, Registry

struct Database(Injectable):
    def __init__(out self):
        pass

comptime reg = Registry().register_keyed[Database, DefaultKey]()

def main() raises:
    var app = Container[type_of(reg)]()
    pass
