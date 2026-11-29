# EXPECTED COMPILE FAILURE: alias-to-alias is not supported (P0-09)
#
# An alias binds to a CLASS provider only. Chaining aliases (A -> B -> C)
# would require B to be an alias, which the registry rejects at registration
# time with the MJDI-E017 diagnostic ("alias target is not a class
# provider"). Alias chains are therefore impossible by construction — see
# docs/alias-semantics.md.
from mjdi import Container, Injectable, Registry

struct Alpha(Injectable):
    def __init__(out self):
        pass

struct Beta(Injectable):
    def __init__(out self):
        pass

struct Gamma(Injectable):
    def __init__(out self):
        pass

def main() raises:
    comptime reg = (
        Registry()
        .register[Alpha]()
        .register[Beta]()
        .register_alias[Beta, Alpha]()
        .register_alias[Gamma, Beta]()
    )
    var app = Container[type_of(reg)]()
