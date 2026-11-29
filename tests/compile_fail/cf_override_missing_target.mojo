# compile-fail: an override replaces an EXISTING registration; overriding a
# type that was never registered is rejected (explicit override semantics).
from mjdi import Container, Injectable, Registry


struct Orphan(Injectable):
    def __init__(out self):
        pass


def main() raises:
    comptime reg = Registry().override[Orphan]()
    var app = Container[type_of(reg)]()
