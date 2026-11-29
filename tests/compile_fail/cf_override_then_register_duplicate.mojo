# compile-fail: after an override, a plain re-registration of the same type
# is still a duplicate (only the override family may replace providers).
from mjdi import Container, Injectable, Registry


struct Svc(Injectable):
    def __init__(out self):
        pass


def main() raises:
    comptime reg = (
        Registry()
        .register[Svc]()
        .override[Svc]()
        .register[Svc]()
    )
    var app = Container[type_of(reg)]()
