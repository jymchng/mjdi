# EXPECTED COMPILE FAILURE: circular alias chain
from mjdi import Container, Injectable, Registry

struct Alpha(Injectable):
    def __init__(out self):
        pass

struct Beta(Injectable):
    def __init__(out self):
        pass

def main() raises:
    comptime reg = (
        Registry()
        .register[Alpha]()
        .register[Beta]()
        .register_alias[Alpha, Beta]()
        .register_alias[Beta, Alpha]()
    )
    var app = Container[type_of(reg)]()
