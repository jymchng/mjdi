# P0-03 golden output: the destructor-time unclosed-resource diagnostics.
#
# The runner runs this file and greps stdout for MJDI-D001 (container
# dropped without close) and MJDI-D002 (scope dropped without close_scope).
# The diagnostics print when each tracked value's lifetime ends (Mojo ends
# value lifetimes at last use), which an in-process assertion cannot
# observe — hence this golden check.
from mjdi import Container, Injectable, Registry
from mjdi.provider import provider_scope


struct Cached(Injectable, Copyable):
    def __init__(out self):
        pass

    def __init__(out self, *, copy: Self):
        pass


def drop_unclosed_container() raises:
    """A tracked container with a cached singleton, never closed."""
    comptime reg = Registry().register[Cached, provider_scope.singleton]()
    var app = Container[type_of(reg), False, False, True, True]()
    _ = app.resolve[Cached]()
    # app dies here, unclosed, with one cached instance -> MJDI-D001


def drop_unclosed_scope() raises:
    """A tracked scope with a cached instance, never closed."""
    comptime reg = Registry().register[Cached, provider_scope.scoped]()
    var app = Container[type_of(reg), False, False, True, True]()
    var scope = app.create_scope()
    _ = scope.resolve[Cached]()
    # scope dies here, unclosed, with one cached instance -> MJDI-D002
    # app is tracked, closed-by-drop with an EMPTY cache -> no diagnostic


def main() raises:
    drop_unclosed_container()
    drop_unclosed_scope()
    print("PASS golden_debug_diagnostics")
