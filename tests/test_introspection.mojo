# Direct runtime coverage for the compile-time introspection surface:
# the `Inject` marker's static query API, registry-chain introspection
# (`provides` / `provides_any` / `kind_of` / `scope_of` / `alias_path_from`)
# across every provider kind, and the `type_name` diagnostic formatter.
# These queries were previously exercised only indirectly (through
# registration guards and diagnostics); this suite drives each one
# directly and asserts its result.
from std.testing import assert_equal

from mjdi import (
    Container,
    Inject,
    Injectable,
    Registry,
    Scope,
)
from mjdi.errors import type_name
from mjdi.provider import provider_kind, provider_scope


# ===----------------------------------------------------------------------=== #
# Fixtures
# ===----------------------------------------------------------------------=== #


struct Db(Copyable):
    """A value-provided configuration type."""
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url


struct Repo(Injectable, Copyable):
    """A transient class provider with an Inject dependency."""
    var db: Inject[Db]

    def __init__(out self):
        self.db = Inject[Db]()

    def __init__(out self, *, copy: Self):
        self.db = copy.db.cloned()

    def url(self) -> String:
        return self.db.value().url


struct Session(Injectable, Copyable):
    """A scoped class provider."""
    var id: Int

    def __init__(out self):
        self.id = 0

    def __init__(out self, *, copy: Self):
        self.id = copy.id


struct Cache(Injectable, Copyable):
    """A singleton class provider."""
    var gen: Int

    def __init__(out self):
        self.gen = 0

    def __init__(out self, *, copy: Self):
        self.gen = copy.gen


struct Token(Copyable):
    """A factory-produced type."""
    var serial: Int

    def __init__(out self, serial: Int):
        self.serial = serial

    def __init__(out self, *, copy: Self):
        self.serial = copy.serial


struct NotRegistered(Copyable):
    # An unregistered type for the negative introspection checks.
    var n: Int

    def __init__(out self):
        self.n = 0


struct Alias(Injectable, Copyable):
    """An alias source type: binds to Repo's provider."""
    var db: Inject[Db]

    def __init__(out self):
        self.db = Inject[Db]()

    def __init__(out self, *, copy: Self):
        self.db = copy.db.cloned()

    def url(self) -> String:
        return self.db.value().url


def make_token() -> Token:
    return Token(7)


# ===----------------------------------------------------------------------=== #
# The registry chain under introspection
# ===----------------------------------------------------------------------=== #


comptime app_registry = (
    Registry()
    .register_value[Db]()
    .register[Repo]()            # transient class provider
    .register[Session, provider_scope.scoped]()
    .register[Cache, provider_scope.singleton]()
    .register_factory[Token, make_token]()
    .register_alias[Alias, Repo]()
)


def main() raises:
    comptime Q = type_of(app_registry)

    # --- Inject marker static surface ---
    comptime dep_name = Inject[Db].dependency_type_name()
    assert_equal(dep_name, "Db", "dependency_type_name reports the wrapped type")

    comptime provided = Inject[Db].is_provided_in[Q]()
    assert_equal(provided, True, "is_provided_in sees the registered dependency")

    comptime missing = Inject[NotRegistered].is_provided_in[Q]()
    assert_equal(missing, False, "is_provided_in is False for an unregistered type")

    comptime transient_dep = Inject[Repo].dependency_scope_in[Q]()
    comptime transient_ok = (
        transient_dep._get_enum_discriminant()
        == provider_scope.transient._get_enum_discriminant()
    )
    assert_equal(
        transient_ok,
        True,
        "dependency_scope_in reports the class provider's transient lifetime",
    )
    comptime scoped_dep = Inject[Session].dependency_scope_in[Q]()
    comptime scoped_ok = (
        scoped_dep._get_enum_discriminant()
        == provider_scope.scoped._get_enum_discriminant()
    )
    assert_equal(
        scoped_ok,
        True,
        "dependency_scope_in reports the scoped lifetime",
    )
    comptime singleton_dep = Inject[Cache].dependency_scope_in[Q]()
    comptime singleton_ok = (
        singleton_dep._get_enum_discriminant()
        == provider_scope.singleton._get_enum_discriminant()
    )
    assert_equal(
        singleton_ok,
        True,
        "dependency_scope_in reports the singleton lifetime",
    )

    # --- chain introspection: provides / provides_any / kind_of / scope_of ---
    assert_equal(Q.provides[Repo](), True, "provides sees the transient class provider")
    assert_equal(Q.provides[Token](), True, "provides sees the factory provider")
    assert_equal(Q.provides[Alias](), True, "provides sees the alias binding")
    assert_equal(Q.provides[Session](), True, "provides sees the scoped provider")

    assert_equal(Q.provides_any[Db](), True, "provides_any sees the value provider")

    comptime repo_kind = Q.kind_of[Repo]()
    comptime class_ok = (
        repo_kind._get_enum_discriminant()
        == provider_kind.class_provider._get_enum_discriminant()
    )
    assert_equal(
        class_ok,
        True,
        "kind_of reports class_provider for the class provider",
    )
    comptime token_kind = Q.kind_of[Token]()
    comptime factory_ok = (
        token_kind._get_enum_discriminant()
        == provider_kind.factory_provider._get_enum_discriminant()
    )
    assert_equal(
        factory_ok,
        True,
        "kind_of reports factory_provider for the factory provider",
    )
    comptime alias_kind = Q.kind_of[Alias]()
    comptime alias_ok = (
        alias_kind._get_enum_discriminant()
        == provider_kind.alias_provider._get_enum_discriminant()
    )
    assert_equal(
        alias_ok,
        True,
        "kind_of reports alias_provider for the alias binding",
    )

    comptime cache_scope = Q.scope_of[Cache]()
    comptime cache_ok = (
        cache_scope._get_enum_discriminant()
        == provider_scope.singleton._get_enum_discriminant()
    )
    assert_equal(
        cache_ok,
        True,
        "scope_of reports the singleton lifetime",
    )
    comptime alias_scope = Q.scope_of[Alias]()
    comptime alias_scope_ok = (
        alias_scope._get_enum_discriminant()
        == provider_scope.transient._get_enum_discriminant()
    )
    assert_equal(
        alias_scope_ok,
        True,
        "the alias inherits its target's transient lifetime",
    )

    # --- alias chain introspection on a healthy (acyclic) chain ---
    assert_equal(
        Q.alias_path_from[Repo, 32]().byte_length(),
        0,
        "alias_path_from is empty when the chain terminates at a non-alias",
    )

    # --- type_name formatting ---
    comptime raw = type_name[Session]()
    assert_equal(raw, "Session", "type_name strips the module qualification")

    # --- the introspected chain actually resolves ---
    var app = Container[Q]()
    app.set_value[Db](Db("db://introspected"))
    assert_equal(app.resolve[Repo]().url(), "db://introspected", "the chain resolves at runtime")
    assert_equal(app.resolve[Alias]().url(), "db://introspected", "the alias resolves at runtime")

    # --- Inject marker runtime state ---
    var unwired = Inject[Db]()
    assert_equal(unwired.is_resolved(), False, "a fresh marker is unresolved")

    print("PASS test_introspection")
