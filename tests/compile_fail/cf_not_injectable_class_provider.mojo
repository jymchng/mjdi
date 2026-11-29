# EXPECTED COMPILE FAILURE: class provider for a non-Injectable type
from mjdi import Container, Registry

struct PlainOldStruct:
    def __init__(out self):
        pass

def main() raises:
    comptime reg = Registry().register[PlainOldStruct]()
    var app = Container[type_of(reg)]()
    var _ = app.resolve[PlainOldStruct]()
