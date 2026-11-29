# P2-03 negative: multi-binding collections require Copyable elements
# (MJDI-E028).
from mjdi import All, Container, Injectable, Registry

struct Token(Movable, Deinitable):
    var _v: Int
    def __init__(out self):
        self._v = 1

struct Consumer(Injectable):
    var tokens: All[Token]

    def __init__(out self):
        self.tokens = All[Token]()

comptime reg = (
    Registry()
    .register[Token]()
    .register[Consumer]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    var consumer = app.resolve[Consumer]()
    pass
