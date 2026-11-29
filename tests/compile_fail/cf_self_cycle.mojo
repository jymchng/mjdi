# EXPECTED COMPILE FAILURE: self-dependency
from mjdi import Container, Injectable, Inject, Registry

struct SelfLoop(Injectable):
    var me: Inject[SelfLoop]
    def __init__(out self):
        self.me = Inject[SelfLoop]()

def main() raises:
    comptime reg = Registry().register[SelfLoop]()
    var app = Container[type_of(reg)]()
