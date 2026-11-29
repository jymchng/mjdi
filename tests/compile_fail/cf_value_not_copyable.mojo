# EXPECTED COMPILE FAILURE: value provider for a non-copyable type
from mjdi import Container, Registry

struct UniqueResource:
    var handle: Int
    def __init__(out self):
        self.handle = 1

def main() raises:
    comptime reg = Registry().register_value[UniqueResource]()
    var app = Container[type_of(reg)]()
