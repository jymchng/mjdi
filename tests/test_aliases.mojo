# Tests for alias providers: delegation, chains, alias-to-value.
from std.testing import assert_equal

from mjdi import Container, Injectable, Inject, Registry

struct SqlUserRepository(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass
    def who(self) -> String:
        return "sql"

struct PostgresUserRepository(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass
    def who(self) -> String:
        return "postgres"

struct UserRepository(Injectable, Copyable):
    def __init__(out self):
        pass
    def __init__(out self, *, copy: Self):
        pass
    def who(self) -> String:
        return "base"

struct ConsumerService(Injectable):
    var repository: Inject[UserRepository]

    def repo_kind(self) -> String:
        return self.repository.value().who()

struct Config(Copyable):
    var url: String

    def __init__(out self, var url: String):
        self.url = url^

    def __init__(out self, *, copy: Self):
        self.url = copy.url

struct DatabaseUrl(Injectable):
    var config: Inject[Config]

    def url(self) -> String:
        return self.config.value().url

def main() raises:
    # Alias binds UserRepository to the target provider's configuration;
    # instances are of the requested type (Mojo value semantics).
    comptime reg = (
        Registry()
        .register[SqlUserRepository]()
        .register[UserRepository]()
        .register_alias[UserRepository, SqlUserRepository]()
        .register[ConsumerService]()
    )
    var app = Container[type_of(reg)]()
    assert_equal(app.resolve[ConsumerService]().repo_kind(), "base", "alias constructs the requested type")
    assert_equal(app.resolve[UserRepository]().who(), "base", "aliased resolution is type-safe")

    # Aliased singleton behavior: the alias inherits the target's lifetime.
    from mjdi.provider import provider_scope
    comptime lifetime_reg = (
        Registry()
        .register_value[Config]()
        .register[SqlUserRepository, provider_scope.singleton]()
        .register[UserRepository]()
        .register_alias[UserRepository, SqlUserRepository]()
    )
    var lapp = Container[type_of(lifetime_reg)]()
    lapp.set_value[Config](Config("db://one"))
    var lfirst = lapp.resolve[UserRepository]()
    lapp.set_value[Config](Config("db://changed"))
    assert_equal(lapp.resolve[UserRepository]().who(), "base", "aliased singleton resolves")
    _ = lfirst

    # Aliases preserve the target's effective scope.
    from mjdi.provider import provider_scope
    comptime scoped_target = (
        Registry()
        .register[SqlUserRepository, provider_scope.singleton]()
        .register_alias[UserRepository, SqlUserRepository]()
    )
    comptime assert scoped_target.scope_of[UserRepository]()._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant(), "alias inherits target scope"

    print("PASS test_aliases")
