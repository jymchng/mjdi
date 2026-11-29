# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# A compile-time-first dependency injection library for Mojo (mjdi).
#
# Declare dependencies through types, register providers at compile time,
# validate the dependency graph before runtime, and resolve instances from a
# specialized container. Services can opt into lifecycle hooks by conforming
# to `InjectableLifecycle` (`post_construct` after wiring, `pre_destruct`
# before mjdi releases a cached instance):
#
#     from mjdi import Container, Injectable, InjectableLifecycle, Inject, Registry
#
#     struct UserRepository(Injectable):
#         def find_by_id(self, user_id: Int) -> String:
#             return String("User")
#
#     struct UserService(Injectable, InjectableLifecycle):
#         var repository: Inject[UserRepository]
#
#         def __init__(out self):
#             self.repository = Inject[UserRepository]()
#
#         def post_construct(mut self) raises:
#             ...  # every Inject field is resolved here
#
#         def pre_destruct(mut self):
#             ...  # runs before close()/close_scope() drops a cached instance
#
#         def get_user(self, user_id: Int) -> String:
#             return self.repository.value().find_by_id(user_id)
#
#     def main() raises:
#         comptime app_registry = (
#             Registry()
#             .register[UserRepository]()
#             .register[UserService]()
#         )
#         var app = Container[app_registry]()
#         var service = app.resolve[UserService]()
#         print(service.get_user(42))
#         app.close()  # release cached instances (pre_destruct fires)
#
# v0.8.0 surface (all additive; see CHANGELOG.md):
# - graph introspection: `graph_json`, `graph_dot`, `explain_resolution`,
#   `registry_summary` (`mjdi/graph.mojo`);
# - typed overrides: `Registry.override*` family (`mjdi/registry.mojo`);
# - runtime validation: `validate_runtime`, `missing_values`,
#   `value_inventory` (`mjdi/container.mojo`);
# - observability: `TraceLog`/`TraceEvent`/`CacheStats`/`RuntimeValidation`
#   (`mjdi/observability.mojo`) with the `traced`/`collect_stats`/
#   `reentrancy_guard` container parameters;
# - lexical guards: `with_scope`, `with_container`, `ScopeGuard`,
#   `ContainerGuard` (`mjdi/guards.mojo`);
# - test helpers: the `mjdi/testing.mojo` assertion family.
#

from .assisted import Assisted
from .container import Container, Scope
from .annotations import is_linear, mjdi_linear
from .decorator import ProviderDecorator
from .dependency_graph import validate_registry
from .dependency_resolver import DependencyResolver
from .graph import explain_resolution, graph_dot, graph_json, registry_summary
from .guards import ContainerGuard, ScopeGuard, with_container, with_scope
from .inject import Inject
from .injectable import Injectable, resolve_dependencies
from .keyed import DefaultKey, Keyed
from .lifecycle import InjectableLifecycle
from .linear import LinearProvider, LinearService
from .observability import CacheStats, RuntimeValidation, TraceEvent, TraceLog
from .multi import All
from .optional import OptionalInject
from .provider import provider_kind, provider_origin, provider_scope
from .registry import Registry, add_provider
from .testing import (
    assert_missing_values,
    assert_resolve_fails_with,
    assert_stats_line,
    assert_trace_count,
    assert_trace_last,
    assert_validate_runtime,
    assert_value_inventory,
)
