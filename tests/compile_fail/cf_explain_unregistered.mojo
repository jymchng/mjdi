# compile-fail: explain_resolution requires a registered service.
from mjdi import Injectable, Registry, explain_resolution


struct Known(Injectable):
    def __init__(out self):
        pass


struct Unknown(Injectable):
    def __init__(out self):
        pass


def main() raises:
    comptime reg = Registry().register[Known]()
    print(explain_resolution[type_of(reg), Unknown]())
