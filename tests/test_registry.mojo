# Tests for the compile-time registry: composition, metadata, immutability.
from std.testing import assert_equal

from mjdi import Registry
from mjdi.provider import provider_kind, provider_scope

struct A:
    def __init__(out self):
        pass
    def who(self) -> String:
        return "A"

struct B:
    def __init__(out self):
        pass
    def who(self) -> String:
        return "B"

struct C:
    def __init__(out self):
        pass

def main() raises:
    # Empty registry provides nothing.
    comptime empty = Registry()
    comptime assert not empty.provides[A](), "empty registry provides nothing"
    assert_equal(empty.provides[A](), False, "empty registry provides nothing")

    # Single registration.
    comptime one = empty.register[A]()
    assert_equal(one.provides[A](), True, "single registration")
    assert_equal(one.provides[B](), False, "unrelated type still unregistered")

    # Chained registration; every intermediate registry stays usable
    # (immutable composition).
    comptime chain = one.register[B]().register[C]()
    assert_equal(chain.provides[A](), True, "chain provides A")
    assert_equal(chain.provides[B](), True, "chain provides B")
    assert_equal(chain.provides[C](), True, "chain provides C")
    assert_equal(one.provides[B](), False, "earlier registry unchanged")
    assert_equal(empty.provides[A](), False, "empty registry unchanged")

    # Provider metadata.
    comptime assert chain.kind_of[A]()._get_enum_discriminant() == provider_kind.class_provider._get_enum_discriminant(), "A is a class provider"

    comptime scoped = chain.register[B, provider_scope.singleton]()
    comptime assert scoped.scope_of[B]()._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant(), "B re-registered as singleton"
    comptime assert chain.scope_of[B]()._get_enum_discriminant() == provider_scope.transient._get_enum_discriminant(), "original keeps transient scope"

    comptime scoped2 = chain.register[C, provider_scope.scoped]()
    comptime assert scoped2.scope_of[C]()._get_enum_discriminant() == provider_scope.scoped._get_enum_discriminant(), "C registered as scoped"

    # Value / factory / alias registration kinds.
    def make_b() raises -> B:
        return B()

    comptime mixed = (
        Registry()
        .register_value[A]()
        .register_factory[B, make_b]()
    )
    comptime assert mixed.kind_of[A]()._get_enum_discriminant() == provider_kind.value_provider._get_enum_discriminant(), "A is a value provider"
    comptime assert mixed.kind_of[B]()._get_enum_discriminant() == provider_kind.factory_provider._get_enum_discriminant(), "B is a factory provider"

    comptime aliased = mixed.register_alias[C, B]()
    assert_equal(aliased.provides[C](), True, "alias provides C")
    comptime assert aliased.kind_of[C]()._get_enum_discriminant() == provider_kind.alias_provider._get_enum_discriminant(), "C is an alias provider"
    comptime assert aliased.scope_of[C]()._get_enum_discriminant() == provider_scope.transient._get_enum_discriminant(), "alias scope follows target"

    print("PASS test_registry")
