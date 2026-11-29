# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Compile-time dependency graph validation.
#
# `validate_registry[registry]()` walks every registered provider and checks:
#
# - **missing providers** — every `Inject[D]` field of every class-provided
#   service must have a registered provider for `D`;
# - **circular dependencies** — the dependency path is followed through
#   `Inject` fields; revisiting a type produces the full cycle path;
# - **lifetime relationships** — a singleton service must not depend on a
#   scoped service (the scoped instance would outlive its scope).
#
# Validation runs entirely at compile time. `Container[registry]` invokes it
# in its constructor, so an invalid graph fails compilation before any
# application code executes. Some conditions still depend on runtime values
# (missing value-provider values, factory failures) and are reported at
# runtime by design.
#

from std.reflection import reflect

from .errors import factory_dep_unregistered_message, type_name
from .inject import ResolvableField, find_cycle_path
from .injectable import Injectable
from .provider import (
    EmptyChain,
    NoDep,
    ProviderQueryable,
    ProviderValidator,
    TypeChain,
    chain_provides_any,
    chain_scope_of,
    is_declared_dep,
    is_scoped_scope,
    is_singleton_scope,
    provider_scope,
)
from .registry import ProviderChain, chain_validate


struct GraphValidator(ProviderValidator):
    """The compile-time validator invoked by registry walks."""

    @staticmethod
    def validate_class[service: AnyType, scope: provider_scope, chain: ProviderQueryable]() -> None:
        """Checks dependencies of a class-provided service.

        The service bound is `AnyType` so linear services (which opt out of
        `Movable`/`Deinitable`) are validated exactly like regular class
        providers.
        """
        check_missing_providers[service, chain]()
        check_dependency_cycles[service, chain]()
        check_scope_rules[service, scope, chain]()

    @staticmethod
    def validate_factory_dep[
        service: AnyType,
        dep: AnyType,
        scope: provider_scope,
        chain: ProviderQueryable,
    ]() -> None:
        """Checks ONE declared factory dependency (P2-12): registration,
        factory-mediated cycles, and lifetime rules.

        Only declared metadata participates — dependencies the factory
        body resolves without declaring remain opaque runtime behavior
        (the re-entrancy guard covers their cycles), and mjdi never
        claims to see them.
        """
        check_factory_dep[service, dep, scope, chain]()

    # Alias validation lives in AliasProvider.validate_with, which references
    # its own concrete type parameters (trait-dispatched generic parameters
    # lose their bounds on the current compiler).


@inline(.always)
def check_missing_providers[T: AnyType, Q: ProviderQueryable]() -> None:
    """Fails compilation when an Inject dependency has no provider."""
    comptime types = reflect[T].field_types()
    comptime count = reflect[T].field_count()
    comptime for i in range(count):
        comptime FT = types[i]
        comptime if conforms_to(FT, ResolvableField):
            comptime if not FT.is_provided_in[Q]():
                comptime specific = FT.missing_dependency_message[Q]()
                comptime assert False, _select_missing_message[T, FT, specific]()


@inline(.always)
def _select_missing_message[T: AnyType, FT: ResolvableField, specific: String]() -> String:
    """Selects the missing-provider message: the wrapper's specific
    message (MJDI-E021 for qualified dependencies, the keyed hint for
    unkeyed ones) when it produced one, the generic MJDI-E007 otherwise.
    The selection is a helper function because comptime conditions on
    computed strings mis-evaluate inside the deep validation-walk
    instantiation context on the target compiler."""
    comptime if specific.byte_length() > 0:
        return specific
    else:
        return _missing_message[T, FT]()


@inline(.always)
def _missing_message[consumer: AnyType, FT: ResolvableField]() -> String:
    """Builds the missing-provider diagnostic from the marker's dep name.

    Stable diagnostic ID: MJDI-E007 (see diagnostics/catalog.json).
    """
    comptime head = "mjdi: no provider is registered for dependency '"
    comptime mid = "' required by '"
    comptime tail = (
        "'. Register it with Registry().register[...] (or a value/factory/"
        "alias provider) before creating a Container. [diagnostic MJDI-E007]"
    )
    return String(comptime (head + FT.dependency_type_name() + mid + type_name[consumer]() + tail))


@inline(.always)
def check_dependency_cycles[T: AnyType, Q: ProviderQueryable]() -> None:
    """Fails compilation when T's dependency graph contains a cycle."""
    comptime path = find_cycle_path[T, Q, EmptyChain]()
    comptime if path.byte_length() > 0:
        comptime assert False, _cycle_message[T, path]()


@inline(.always)
def _cycle_message[T: AnyType, path: String]() -> String:
    """The circular-dependency diagnostic.

    Stable diagnostic ID: MJDI-E015 (see diagnostics/catalog.json).
    """
    comptime head = "mjdi: circular dependency detected involving '"
    comptime mid = "'. Dependency path: "
    comptime tail = (
        ". Break the cycle by restructuring the dependency graph, using a "
        "factory provider, or moving the shared state behind a value or "
        "factory provider. [diagnostic MJDI-E015]"
    )
    return String(comptime (head + type_name[T]() + mid + path + tail))


@inline(.always)
def check_scope_rules[T: AnyType, scope: provider_scope, Q: ProviderQueryable]() -> None:
    """Fails compilation on unsupported lifetime relationships."""
    comptime if is_singleton_scope[scope]():
        comptime types = reflect[T].field_types()
        comptime count = reflect[T].field_count()
        comptime for i in range(count):
            comptime FT = types[i]
            comptime if conforms_to(FT, ResolvableField):
                comptime dep_scope = FT.dependency_scope_in[Q]()
                comptime if is_scoped_scope[dep_scope]():
                    comptime assert False, _scope_conflict_message[T, FT]()


@inline(.always)
def _scope_conflict_message[consumer: AnyType, FT: ResolvableField]() -> String:
    """The lifetime-relationship diagnostic.

    Stable diagnostic ID: MJDI-E016 (see diagnostics/catalog.json).
    """
    comptime head = "mjdi: invalid lifetime relationship: singleton provider '"
    comptime mid = "' depends on scoped provider '"
    comptime tail = (
        "'. A singleton instance cannot depend on a per-scope instance "
        "because the scoped instance would outlive its scope. Make the "
        "dependency singleton or transient instead. [diagnostic MJDI-E016]"
    )
    return String(
        comptime (head + type_name[consumer]() + mid + FT.dependency_type_name() + tail)
    )


@inline(.always)
def check_factory_dep[T: AnyType, D: AnyType, scope: provider_scope, Q: ProviderQueryable]() -> None:
    """Checks ONE declared factory dependency (P2-12).

    - registered: the dependency must exist (MJDI-E027);
    - cycles: the declared edge joins the compile-time cycle walk
      (MJDI-E015 — the walk starts from the dependency with the factory's
      service already seen, so factory-mediated cycles back into the
      factory's own service are detected wherever the walk re-enters it);
    - lifetime: a singleton factory cannot declare a scoped dependency
      (MJDI-E016, the same rule as Inject fields).
    """
    comptime assert chain_provides_any[Q, D](), factory_dep_unregistered_message[T, D]()
    comptime path = find_cycle_path[D, Q, TypeChain[T, EmptyChain]]()
    comptime if path.byte_length() > 0:
        comptime assert False, _factory_cycle_message[T, D, path]()
    comptime if is_singleton_scope[scope]():
        comptime if conforms_to(D, Movable & Deinitable):
            comptime dep_scope = chain_scope_of[Q, D]()
            comptime if is_scoped_scope[dep_scope]():
                comptime assert False, _factory_scope_conflict_message[T, D]()


@inline(.always)
def _factory_cycle_message[T: AnyType, D: AnyType, path: String]() -> String:
    """The factory-mediated cycle diagnostic.

    Same condition as `_cycle_message` (MJDI-E015); the spelling names
    the declared factory edge the cycle passes through.
    """
    comptime head = "mjdi: circular dependency detected involving '"
    comptime mid = "' through the declared factory dependency '"
    comptime tail_a = "'. Dependency path: "
    comptime tail_b = (
        ". Break the cycle by restructuring the dependency graph, using a "
        "factory provider, or moving the shared state behind a value or "
        "factory provider. [diagnostic MJDI-E015]"
    )
    return String(
        comptime (
            head + type_name[T]() + mid + type_name[D]() + tail_a + path + tail_b
        )
    )


@inline(.always)
def _factory_scope_conflict_message[T: AnyType, D: AnyType]() -> String:
    """The factory singleton-scoped conflict diagnostic.

    Same condition as `_scope_conflict_message` (MJDI-E016); the spelling
    names the declared factory dependency.
    """
    comptime head = "mjdi: invalid lifetime relationship: singleton factory '"
    comptime mid = "' declares a scoped dependency '"
    comptime tail = (
        "'. A singleton instance cannot depend on a per-scope instance "
        "because the scoped instance would outlive its scope. Make the "
        "dependency singleton or transient instead. [diagnostic MJDI-E016]"
    )
    return String(comptime (head + type_name[T]() + mid + type_name[D]() + tail))


def validate_registry[Q: AnyType]() -> None:
    """Validates a registry's whole dependency graph at compile time.

    Instantiating `Container[registry]` calls this automatically; it is
    exported so applications and tests can trigger the same diagnostics
    explicitly.
    """
    comptime if conforms_to(Q, ProviderQueryable):
        comptime if conforms_to(Q, ProviderChain):
            chain_validate[Q, GraphValidator]()
    return
