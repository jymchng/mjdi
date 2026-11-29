# EXPECTED COMPILE FAILURE: duplicate class provider registration
from mjdi import Container, Registry

struct ServiceA:
    def __init__(out self):
        pass

def main() raises:
    comptime reg = Registry().register[ServiceA]().register[ServiceA]()
    var app = Container[type_of(reg)]()
