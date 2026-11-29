# ===----------------------------------------------------------------------=== #
# Example 04: alias bindings and lifetime inheritance.
# ===----------------------------------------------------------------------=== #
# Aliases bind a requested type to the LIFETIME of another provider.
#
# Mojo's value type system has no subtyping, so an alias cannot hand out an
# instance of a different type. Resolving `UserRepository` (the alias)
# therefore constructs `UserRepository` itself, but caches it with the
# effective scope of the target: here `SqlUserRepository` is registered as a
# singleton, so the aliased `UserRepository` is also constructed only once
# per container.
#
# The observable effect — captured with a construction-time snapshot of the
# `AppConfig` value:
#
# - through the alias: both resolutions report the first revision (`r1`),
#   because the canonical instance was built before the config changed;
# - without the alias (plain transient registration): the second resolution
#   rebuilds and reports the new revision (`r2`).
#
# To share an IMPLEMENTATION between types, prefer composition
# (`var impl: Inject[SqlUserRepository]`).
#
# Run from the project root:
#
#     mojo run -I . examples/alias_bindings/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope


struct AppConfig(Copyable):
    """Runtime value used as a construction-time revision stamp."""

    var revision: String

    def __init__(out self, var revision: String):
        self.revision = revision^

    def __init__(out self, *, copy: Self):
        self.revision = copy.revision


struct SqlUserRepository(Injectable, Copyable):
    """The concrete repository, registered as a singleton."""

    var config: Inject[AppConfig]

    def __init__(out self):
        self.config = Inject[AppConfig]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def revision(self) -> String:
        return self.config.value().revision


struct UserRepository(Injectable, Copyable):
    """The domain-facing type, aliased to the concrete repository."""

    var config: Inject[AppConfig]

    def __init__(out self):
        self.config = Inject[AppConfig]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def revision(self) -> String:
        return self.config.value().revision


def run_demo() raises -> String:
    """Contrasts alias-inherited singleton caching with plain transient."""
    comptime alias_registry = (
        Registry()
        .register_value[AppConfig]()
        .register[SqlUserRepository, provider_scope.singleton]()
        .register_alias[UserRepository, SqlUserRepository]()
    )
    var alias_app = Container[type_of(alias_registry)]()
    alias_app.set_value[AppConfig](AppConfig("r1"))

    # First resolution constructs and caches the canonical instance.
    var first = alias_app.resolve[UserRepository]().revision()

    # The container's config changes; the aliased singleton does not
    # rebuild — consumers keep receiving copies of the first construction.
    alias_app.set_value[AppConfig](AppConfig("r2"))
    var second = alias_app.resolve[UserRepository]().revision()

    # Without the alias, a transient provider rebuilds on every resolve.
    comptime plain_registry = (
        Registry()
        .register_value[AppConfig]()
        .register[UserRepository]()
    )
    var plain_app = Container[type_of(plain_registry)]()
    plain_app.set_value[AppConfig](AppConfig("r1"))
    var _ = plain_app.resolve[UserRepository]()
    plain_app.set_value[AppConfig](AppConfig("r2"))
    var rebuilt = plain_app.resolve[UserRepository]().revision()

    return first + String(" | ") + second + String(" | plain:") + rebuilt


def main() raises:
    print(run_demo())
