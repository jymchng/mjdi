# P2-01 negative: a keyed singleton hands out copies, so the service
# must be Copyable (MJDI-E002, keyed spelling).
from mjdi import Container, Injectable, Registry
from mjdi.provider import provider_scope

struct Handle(Movable, Deinitable):
    var _fd: Int
    def __init__(out self):
        self._fd = 3

struct HandleKey: pass

comptime reg = (
    Registry()
    .register_keyed[Handle, HandleKey, provider_scope.singleton]()
)

def main() raises:
    var app = Container[type_of(reg)]()
    pass
