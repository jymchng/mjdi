# Tests for the re-entrancy guard (P1-20): runtime detection of recursive
# resolution in dependency cycles the compile-time graph validation cannot
# see — cycles created by CUSTOM CONSTRUCTION code (a custom `create`
# override resolving services that resolve the service again). The tests
# cover direct and indirect cycles, the diagnostic path and ID, guard-state
# cleanup after the error, and the disabled-guard escape hatch.
from std.testing import assert_equal, assert_true

from mjdi import Container, DependencyResolver, Inject, Injectable, Registry
from mjdi.testing import assert_resolve_fails_with


# --- direct custom-create cycle: A.create resolves B; B.create resolves A ---
struct CycleA(Injectable):
    def __init__(out self):
        pass

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        _ = r.resolve[CycleB]()
        var a = CycleA()
        return a^


struct CycleB(Injectable):
    def __init__(out self):
        pass

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        _ = r.resolve[CycleA]()
        var b = CycleB()
        return b^


# --- indirect custom-create cycle: X -> Y -> Z -> X ---
struct CycX(Injectable):
    def __init__(out self):
        pass

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        _ = r.resolve[CycY]()
        var x = CycX()
        return x^


struct CycY(Injectable):
    def __init__(out self):
        pass

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        _ = r.resolve[CycZ]()
        var y = CycY()
        return y^


struct CycZ(Injectable):
    def __init__(out self):
        pass

    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self:
        _ = r.resolve[CycX]()
        var z = CycZ()
        return z^


# --- a healthy graph (no cycles): the guard costs nothing observable ---
struct Leaf(Injectable):
    def __init__(out self):
        pass


struct Middle(Injectable):
    var leaf: Inject[Leaf]
    def __init__(out self):
        self.leaf = Inject[Leaf]()


comptime direct_reg = Registry().register[CycleA]().register[CycleB]()
comptime indirect_reg = Registry().register[CycX]().register[CycY]().register[CycZ]()
comptime healthy_reg = Registry().register[Leaf]().register[Middle]()


def main() raises:
    # --- A. direct custom-create cycle: detected, with the repeated service
    # --- and the full path in the diagnostic ---
    var direct = Container[type_of(direct_reg)]()
    var caught = False
    var message = String("")
    try:
        _ = direct.resolve[CycleA]()
    except e:
        caught = True
        message = String(e)
    assert_true(caught, "the direct custom-create cycle is detected at runtime")
    assert_true(message.find("re-entrant resolution of 'CycleA'") >= 0, "the repeated service is named")
    assert_true(message.find("CycleA -> CycleB -> CycleA") >= 0, "the resolution path includes the full cycle")
    assert_true(message.find("MJDI-R003") >= 0, "the diagnostic ID is embedded for tooling")
    assert_true(
        message.find("custom create override or a linear constructor") >= 0,
        "the diagnostic explains the cause",
    )

    # --- B. indirect custom-create cycle: same detection, longer path ---
    var indirect = Container[type_of(indirect_reg)]()
    var caught2 = False
    var message2 = String("")
    try:
        _ = indirect.resolve[CycX]()
    except e:
        caught2 = True
        message2 = String(e)
    assert_true(caught2, "the indirect cycle is detected")
    assert_true(message2.find("CycX -> CycY -> CycZ -> CycX") >= 0, "the full indirect path is reported")

    # --- C. guard-state cleanup after the error: a later resolution of a
    # --- DIFFERENT service works; the failed service resolves again (and
    # --- fails again — proving no stale 'active' flag lingers forever, the
    # --- error is a real error, not a poisoned container) ---
    var again = Container[type_of(direct_reg)]()
    var first = False
    var second = False
    try:
        _ = again.resolve[CycleA]()
    except e:
        first = True
    try:
        _ = again.resolve[CycleA]()
    except e:
        second = True
    assert_true(first and second, "the guard state is clean after an error (both attempts detect freshly)")
    var other = Container[type_of(direct_reg)]()
    # CycleB.create also cycles (B -> A -> B); resolving the *other* member
    # of the cycle detects it too — no cross-contamination of flags.
    var from_b = False
    try:
        _ = other.resolve[CycleB]()
    except e:
        from_b = True
    assert_true(from_b, "resolving the other cycle member detects the cycle as well")

    # --- D. healthy graphs resolve fine with the guard on (default) ---
    var healthy = Container[type_of(healthy_reg)]()
    var m = healthy.resolve[Middle]()
    assert_true(m.leaf.is_resolved(), "healthy graphs resolve with the guard enabled")

    # --- E. the guard can be disabled for proven-acyclic hot paths ---
    var unguarded = Container[type_of(healthy_reg), False, False, False]()
    var m2 = unguarded.resolve[Middle]()
    assert_true(m2.leaf.is_resolved(), "the disabled-guard specialization resolves identically")

    # --- F. scopes guard their own resolutions ---
    var scope_container = Container[type_of(direct_reg)]()
    var scope = scope_container.create_scope()
    var scope_caught = False
    try:
        _ = scope.resolve[CycleA]()
    except e:
        scope_caught = True
    assert_true(scope_caught, "scope resolutions are guarded too")

    print("PASS test_reentrancy")
