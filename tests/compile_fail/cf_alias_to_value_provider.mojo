# EXPECTED COMPILE FAILURE: alias bound to a value provider
from mjdi import Container, Injectable, Registry

struct Config(Copyable):
    var url: String
    def __init__(out self, var url: String):
        self.url = url^
    def __init__(out self, *, copy: Self):
        self.url = copy.url

struct Alias(Injectable):
    def __init__(out self):
        pass

def main() raises:
    comptime reg = (
        Registry()
        .register_value[Config]()
        .register_alias[Alias, Config]()
    )
    var app = Container[type_of(reg)]()
