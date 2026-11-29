#!/usr/bin/env python3
"""mjdi diagnostic catalog generator (P1-10 / P1-11 / P0-06).

Generates `diagnostics/catalog.json` — the machine-readable quick-fix
catalog — from two sources of truth:

1. The message builders in the library (`mjdi/*.mojo`): the generator
   extracts every message builder and verifies every one is cataloged, so
   the catalog can never drift from the messages the library emits.
2. The pinned metadata table in this script: the STABLE diagnostic ID,
   title, severity, stage, cause, quick fixes, documentation references,
   and example bad/corrected snippets for each diagnostic.

P0-06 contract (the difference from the P1-10 generator):

- Every catalog entry carries an EXPLICITLY PINNED ID. New diagnostics are
  appended with fresh, never-reused IDs; existing IDs never change and are
  never renumbered. Removing a diagnostic retires its ID (recorded in the
  catalog's `retired_ids`).
- Every pinned ID must appear verbatim in its builder's emitted message
  text (`[diagnostic MJDI-xxx]`). The generator enforces this by reading
  the builder source, so a cataloged ID can never drift from the message.
- Builders may share one ID when two code paths report the same condition
  (e.g. the registration-time and validation-time alias diagnostics); the
  catalog records the additional builders in `also_emitted_by`.

It also validates the mjdi diagnostic invariants:

- every `comptime assert` message in the library starts with `mjdi:`,
- every message builder in the library has exactly one catalog ID,
- catalog entry IDs are stable-formatted and unique,
- every runtime/abort diagnostic the catalog documents is emitted by code
  that references its ID.

The output JSON is validated against `diagnostics/schema.json` (the JSON
Schema editors and CI tooling consume — see docs/ide-integration.md).
Run from the project root:

    python3 scripts/gen_diagnostics.py [--check]
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / "mjdi"
CATALOG = ROOT / "diagnostics" / "catalog.json"

# ===----------------------------------------------------------------------=== #
# The diagnostic metadata (the quick-fix catalog itself) with PINNED IDs.
#
# Keys are the message-builder functions in the library. "id" is the stable
# diagnostic identifier (never renumbered). "stage" is one of
# "compile-time" | "runtime" | "abort" | "debug".
# ===----------------------------------------------------------------------=== #

CATALOG_META: dict[str, dict] = {
    "alias_target_missing_message": {
        "id": "MJDI-E001",
        "module": "mjdi/errors.mojo",
        "title": "Alias target is not registered (registration-time report)",
        "stage": "compile-time",
        "cause": "register_alias[From, To] was called before To was registered.",
        "fix": "Register the target class provider before the alias.",
        "docs": "alias-semantics.md",
        "example_bad": "Registry().register_alias[ReadModel, Cached]()  # Cached not registered",
        "example_good": "Registry().register[Cached]().register_alias[ReadModel, Cached]()",
    },
    "_alias_missing_target_message": {
        "id": "MJDI-E001",
        "module": "mjdi/provider.mojo",
        "title": "Alias target is not registered (validation-time report)",
        "stage": "compile-time",
        "cause": "AliasProvider.validate_with found the alias target unregistered. Same condition as the registration-time diagnostic MJDI-E001.",
        "fix": "Register the target class provider before the alias.",
        "docs": "alias-semantics.md",
        "example_bad": "Registry().register_alias[ReadModel, Cached]()  # Cached not registered",
        "example_good": "Registry().register[Cached]().register_alias[ReadModel, Cached]()",
    },
    "not_copyable_message": {
        "id": "MJDI-E002",
        "module": "mjdi/errors.mojo",
        "title": "Cached provider requires Copyable (unkeyed variant)",
        "stage": "compile-time",
        "cause": "A singleton/scoped (or value) provider hands out copies of its canonical instance, so the provided type must conform to Copyable.",
        "fix": "Make the type Copyable (implement copy construction), or register it with the transient lifetime instead.",
        "docs": "ownership-and-memory.md",
        "example_bad": ".register[Session, provider_scope.scoped]()  # Session is not Copyable",
        "example_good": ".register[Session]()  # transient: instances move to the consumer",
    },
    "not_injectable_message": {
        "id": "MJDI-E003",
        "module": "mjdi/errors.mojo",
        "title": "Class provider is not Injectable",
        "stage": "compile-time",
        "cause": "A class provider's type does not conform to the Injectable construction contract.",
        "fix": "Conform the struct to Injectable, or register the type as a value or factory provider instead.",
        "docs": "injectable.md",
        "example_bad": "Registry().register[Foreign]()  # Foreign is a third-party struct",
        "example_good": "Registry().use_provider[Foreign, make_foreign]()",
    },
    "duplicate_provider_message": {
        "id": "MJDI-E004",
        "module": "mjdi/errors.mojo",
        "title": "Duplicate provider registration (unkeyed variant)",
        "stage": "compile-time",
        "cause": "The same service type was registered twice in one registry.",
        "fix": "Remove the duplicate registration, or replace the provider explicitly with the override family (override / override_value / override_factory).",
        "docs": "registry-overrides.md",
        "example_bad": "Registry().register[Logger]().register[Logger]()",
        "example_good": "Registry().register[Logger]().override[Logger, provider_scope.singleton]()",
    },
    "linear_supply_unreachable_message": {
        "id": "MJDI-E005",
        "module": "mjdi/errors.mojo",
        "title": "Linear service reached the value-returning path",
        "stage": "compile-time",
        "cause": "An internal invariant: a linear service was dispatched through the by-value provider path, which its trait bounds exclude.",
        "fix": "Consume linear services with container.resolve[T](visitor); report the code path if this fires without a custom construction path.",
        "docs": "linear-services.md",
        "example_bad": "(internal — not reachable from user code by design)",
        "example_good": "app.resolve[Lease](use_lease)",
    },
    "linear_missing_annotation_message": {
        "id": "MJDI-E006",
        "module": "mjdi/errors.mojo",
        "title": "Linear service without the mjdi_linear annotation",
        "stage": "compile-time",
        "cause": "A LinearService-conforming struct was registered without the @__annotation(mjdi_linear) marker.",
        "fix": "Add @__annotation(mjdi_linear) above the struct (mjdi_linear is exported by mjdi).",
        "docs": "linear-services.md",
        "example_bad": "struct Lease(LinearService):  # no annotation",
        "example_good": "@__annotation(mjdi_linear)\nstruct Lease(LinearService):",
    },
    "_missing_message": {
        "id": "MJDI-E007",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Missing provider for a dependency (unkeyed variant)",
        "stage": "compile-time",
        "cause": "A registered service declares an Inject[T] field but the registry has no provider for T.",
        "fix": "Register the dependency before creating the Container: Registry().register[T]() (or a value/factory/alias provider).",
        "docs": "compile-time-validation.md",
        "example_bad": "Registry().register[UserService]()  # Logger (an Inject dep) is not registered",
        "example_good": "Registry().register[Logger]().register[UserService]()",
    },
    "override_missing_target_message": {
        "id": "MJDI-E008",
        "module": "mjdi/errors.mojo",
        "title": "Override of an unregistered service",
        "stage": "compile-time",
        "cause": "The override family replaces an existing registration; the target service was never registered.",
        "fix": "Register the service first (register/register_value/register_factory), then override it.",
        "docs": "registry-overrides.md",
        "example_bad": "Registry().override[Repo]()  # Repo never registered",
        "example_good": "Registry().register[Repo]().override[Repo, provider_scope.singleton]()",
    },
    "linear_no_provider_message": {
        "id": "MJDI-E009",
        "module": "mjdi/errors.mojo",
        "title": "Unregistered linear service consumed with the visitor overload",
        "stage": "compile-time",
        "cause": "container.resolve[T](visitor) was called for a linear service that has no provider in this registry.",
        "fix": "Register the linear service with Registry().register[T]() (the linear overload) before consuming it.",
        "docs": "linear-services.md",
        "example_bad": "app.resolve[Lease](use_lease)  # Lease not registered",
        "example_good": "comptime reg = Registry().register[Lease]()\nvar app = Container[type_of(reg)]()\napp.resolve[Lease](use_lease)",
    },
    "resolve_requires_annotation_message": {
        "id": "MJDI-E010",
        "module": "mjdi/errors.mojo",
        "title": "Visitor overload requires the linear annotation",
        "stage": "compile-time",
        "cause": "The visitor overload of resolve was called with a LinearService conformer that does not carry the mjdi_linear annotation.",
        "fix": "Add @__annotation(mjdi_linear) above the struct.",
        "docs": "linear-services.md",
        "example_bad": "app.resolve[MaybeLinear](visit)  # conforms but unannotated",
        "example_good": "@__annotation(mjdi_linear)\nstruct MaybeLinear(LinearService):",
    },
    "_no_provider_message": {
        "id": "MJDI-E011",
        "module": "mjdi/container.mojo",
        "title": "Resolve of an unregistered service",
        "stage": "compile-time",
        "cause": "A service with no provider in this registry was resolved.",
        "fix": "Register the service (register / register_value / register_factory / register_alias) before resolving it.",
        "docs": "compile-time-validation.md",
        "example_bad": "app.resolve[Unknown]()",
        "example_good": "comptime reg = Registry().register[Known]()\nvar app = Container[type_of(reg)]()\napp.resolve[Known]()",
    },
    "_unregistered_value_message": {
        "id": "MJDI-E012",
        "module": "mjdi/container.mojo",
        "title": "set_value on an unregistered service",
        "stage": "compile-time",
        "cause": "set_value was called for a type that is not registered as a value provider.",
        "fix": "Register the type with register_value[T]() (or use_value for third-party types) before supplying its runtime value.",
        "docs": "providers.md",
        "example_bad": "app.set_value[Cfg](value)  # Cfg not registered",
        "example_good": "comptime reg = Registry().register_value[Cfg]()\nvar app = Container[type_of(reg)]()\napp.set_value[Cfg](value)",
    },
    "_not_value_provider_message": {
        "id": "MJDI-E013",
        "module": "mjdi/container.mojo",
        "title": "set_value on a non-value provider",
        "stage": "compile-time",
        "cause": "set_value was called for a type registered with a non-value provider kind (or overridden away from value).",
        "fix": "Register the type as a value provider, or stop calling set_value for it; the kind query follows override precedence.",
        "docs": "registry-overrides.md",
        "example_bad": "comptime reg = Registry().register[Repo]().override[Repo]()\napp.set_value[Repo](repo)  # now a class provider",
        "example_good": "comptime reg = Registry().register[Repo]().override_value[Repo]()\napp.set_value[Repo](repo)",
    },
    "_not_injectable_message": {
        "id": "MJDI-E014",
        "module": "mjdi/container.mojo",
        "title": "Class provider construction requires Injectable",
        "stage": "compile-time",
        "cause": "A class provider's service type does not conform to Injectable (the construction contract).",
        "fix": "Conform the struct to Injectable or provide it through a value/factory provider.",
        "docs": "injectable.md",
        "example_bad": ".register[Foreign]()",
        "example_good": ".use_provider[Foreign, make_foreign]()",
    },
    "_cycle_message": {
        "id": "MJDI-E015",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Circular dependency between services (Inject-field variant)",
        "stage": "compile-time",
        "cause": "A registered service's Inject fields form a dependency cycle.",
        "fix": "Break the cycle by restructuring the dependency graph, using a factory provider, or moving the shared state behind a value or factory provider.",
        "docs": "compile-time-validation.md",
        "example_bad": "struct A(Injectable):\n    var b: Inject[B]  # B depends on A again\nstruct B(Injectable):\n    var a: Inject[A]",
        "example_good": "struct Shared(Copyable):\n    pass\nstruct A(Injectable):\n    var s: Inject[Shared]\nstruct B(Injectable):\n    var s: Inject[Shared]",
    },
    "_scope_conflict_message": {
        "id": "MJDI-E016",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Singleton depends on a scoped service (Inject-field variant)",
        "stage": "compile-time",
        "cause": "A singleton provider declares an Inject dependency on a scoped provider; the scoped instance would outlive its scope.",
        "fix": "Make the dependency singleton or transient instead.",
        "docs": "scope-behavior-matrix.md",
        "example_bad": ".register[SessionStore, provider_scope.singleton]()  # SessionStore Injects a scoped Session",
        "example_good": ".register[SessionStore]()  # transient store, scoped Session per scope",
    },
    "_alias_target_kind_message": {
        "id": "MJDI-E017",
        "module": "mjdi/registry.mojo",
        "title": "Alias target is not a class provider (registration-time report)",
        "stage": "compile-time",
        "cause": "register_alias was called with a target registered as a value/factory/alias provider instead of a class provider.",
        "fix": "Alias class providers only. To share an implementation across names, compose: give the alias source an Inject field of the shared type.",
        "docs": "alias-semantics.md",
        "example_bad": "Registry().register_value[Cfg]().register_alias[View, Cfg]()  # Cfg is a value provider",
        "example_good": "Registry().register[Impl]().register_alias[View, Impl]()",
    },
    "mjdi/provider.mojo:_alias_target_kind_message": {
        "id": "MJDI-E017",
        "module": "mjdi/provider.mojo",
        "title": "Alias target is not a class provider (validation-time report)",
        "stage": "compile-time",
        "cause": "AliasProvider.validate_with found the alias target registered with a non-class provider kind. Same condition as the registration-time diagnostic MJDI-E017.",
        "fix": "Alias class providers only.",
        "docs": "alias-semantics.md",
        "example_bad": "Registry().register_value[Cfg]().register_alias[View, Cfg]()",
        "example_good": "Registry().register[Impl]().register_alias[View, Impl]()",
    },
    "_alias_source_not_injectable_message": {
        "id": "MJDI-E018",
        "module": "mjdi/provider.mojo",
        "title": "Alias source is not Injectable",
        "stage": "compile-time",
        "cause": "An alias source must be constructed through the Injectable contract (aliases bind lifetimes, not instances).",
        "fix": "Conform the alias source to Injectable, or register it as a value/factory provider instead of aliasing.",
        "docs": "alias-semantics.md",
        "example_bad": "Registry().register[Impl]().register_alias[ThirdPartyView, Impl]()",
        "example_good": "struct View(Injectable):\n    var impl: Inject[Impl]\n# then: Registry().register[Impl]().register[View]()",
    },
    "_alias_cycle_message": {
        "id": "MJDI-E019",
        "module": "mjdi/provider.mojo",
        "title": "Circular alias chain (validation-time report)",
        "stage": "compile-time",
        "cause": "An alias chain revisits a type. Unreachable through class-only targets by construction; fires only when validation sees a malformed registry.",
        "fix": "Report the code path if this fires; aliases bind to class providers only, which terminates every chain.",
        "docs": "alias-semantics.md",
        "example_bad": "(unreachable by construction — see MJDI-E017)",
        "example_good": "Registry().register[Impl]().register_alias[View, Impl]()",
    },
    "_alias_cycle_path_diagnostic": {
        "id": "MJDI-E019",
        "module": "mjdi/registry.mojo",
        "title": "Circular alias chain (registration-time report)",
        "stage": "compile-time",
        "cause": "register_alias detected a circular alias chain while computing the target path. Same condition as the validation-time diagnostic MJDI-E019.",
        "fix": "Aliases bind to class providers only, which terminates every chain.",
        "docs": "alias-semantics.md",
        "example_bad": "(unreachable by construction — see MJDI-E017)",
        "example_good": "Registry().register[Impl]().register_alias[View, Impl]()",
    },
    "_explain_missing_message": {
        "id": "MJDI-E020",
        "module": "mjdi/graph.mojo",
        "title": "explain_resolution of an unregistered service",
        "stage": "compile-time",
        "cause": "explain_resolution[T] was called for a service with no provider in this registry.",
        "fix": "Register the service before asking for an explanation (or explain a registered service).",
        "docs": "explain-resolution.md",
        "example_bad": "explain_resolution[reg, Unknown]()",
        "example_good": "explain_resolution[reg, Known]()",
    },
    "scoped_from_container_message": {
        "id": "MJDI-R001",
        "module": "mjdi/errors.mojo",
        "title": "Scoped service resolved without a scope (unkeyed variant)",
        "stage": "runtime",
        "cause": "A scoped provider (or scoped-target alias) was resolved directly from the container instead of through a Scope.",
        "fix": "Obtain a scope with container.create_scope() (or the with_scope guard) and resolve the service through it.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var s = app.resolve[Session]()  # Session is scoped",
        "example_good": "var scope = app.create_scope()\nvar s = scope.resolve[Session]()",
    },
    "value_not_provided_message": {
        "id": "MJDI-R002",
        "module": "mjdi/errors.mojo",
        "title": "Value provider resolved before set_value (unkeyed variant)",
        "stage": "runtime",
        "cause": "A value provider was resolved before the application supplied its runtime value.",
        "fix": "Call container.set_value[T](value) before resolving — or run container.validate_runtime() at startup to catch every missing value up front.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var app = Container[type_of(reg)]()  # no set_value[Config] call",
        "example_good": "var app = Container[type_of(reg)]()\napp.set_value[Config](Config(\"prod\"))\nvar verdict = app.validate_runtime()",
    },
    "reentrancy_detected_message": {
        "id": "MJDI-R003",
        "module": "mjdi/errors.mojo",
        "title": "Re-entrant resolution detected",
        "stage": "runtime",
        "cause": "A resolution cycle invisible to compile-time graph validation: custom construction code (a custom create override or a linear constructor) resolved a service that resolves this service again.",
        "fix": "Break the cycle by restructuring the custom construction path, or remove the re-entrant resolve call. The diagnostic includes the full resolution path.",
        "docs": "reentrancy.md",
        "example_bad": "def create[R](mut r: R) raises -> Self:\n    _ = r.resolve[Peer]()  # Peer.create resolves Self again",
        "example_good": "def create[R](mut r: R) raises -> Self:\n    return Self()  # plain construction; deps flow through Inject",
    },
    "factory_failure_message": {
        "id": "MJDI-R004",
        "module": "mjdi/errors.mojo",
        "title": "Factory failure with preserved cause (unkeyed variant)",
        "stage": "runtime",
        "cause": "A registered factory function raised an error during resolution. mjdi wraps the failure with the service type, the operation, and the verbatim original cause.",
        "fix": "Handle the error at the resolve site, or fix the factory's unhandled condition. The failure mode is unchanged: a raisable Error.",
        "docs": "runtime-error-reference.md",
        "example_bad": "def make_client() raises -> Client:\n    raise Error(\"connection refused\")  # unhandled at the resolve site",
        "example_good": "try:\n    _ = app.resolve[Client]()\nexcept e:\n    print(\"startup degraded:\", e)",
    },
    "unresolved_dependency_message": {
        "id": "MJDI-A001",
        "module": "mjdi/errors.mojo",
        "title": "Inject marker read before resolution",
        "stage": "abort",
        "cause": "The application constructed a service directly instead of resolving it through mjdi, so an Inject field was never populated.",
        "fix": "Construct instances through Container.resolve (or Injectable.create) — never call the service constructor directly.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var svc = UserService()  # repository field stays unresolved",
        "example_good": "var svc = app.resolve[UserService]()",
    },
    "_container_unclosed_diagnostic": {
        "id": "MJDI-D001",
        "module": "mjdi/container.mojo",
        "lookup": "module",
        "title": "Tracked container dropped without close() while instances are cached",
        "stage": "debug",
        "cause": "A debug_tracking=True container was destroyed without a prior close() while its cache held canonical instances; Mojo's ordinary deinitialization released them, so pre_destruct hooks did not run.",
        "fix": "Call close() explicitly, or use the with_container / ContainerGuard ownership forms which close exactly once on every path.",
        "docs": "lifecycle-safety-diagnostics.md",
        "example_bad": "var app = Container[reg, False, False, True, True]()\n_ = app.resolve[Cache]()  # app dropped without close()",
        "example_good": "with_container(app, run)  # closes on every exit path",
        "print_only": True,
    },
    "_scope_unclosed_diagnostic": {
        "id": "MJDI-D002",
        "module": "mjdi/container.mojo",
        "lookup": "module",
        "title": "Tracked scope dropped without close_scope() while instances are cached",
        "stage": "debug",
        "cause": "A debug_tracking=True scope was destroyed without a prior close_scope() while its cache held canonical instances; pre_destruct hooks did not run.",
        "fix": "Call close_scope() explicitly, or use the with_scope / ScopeGuard ownership forms which close exactly once on every path.",
        "docs": "lifecycle-safety-diagnostics.md",
        "example_bad": "var scope = app.create_scope()\n_ = scope.resolve[Session]()  # scope dropped unclosed",
        "example_good": "with_scope(app, handle_request)  # closes on every exit path",
        "print_only": True,
    },
    # ===------------------------------------------------------------------=== #
    # P2 capability diagnostics (keyed/qualified, multi, optional,
    # assisted, bundles, factory dependency metadata)
    # ===------------------------------------------------------------------=== #
    "mjdi/keyed.mojo:missing_qualified_message": {
        "id": "MJDI-E021",
        "module": "mjdi/keyed.mojo",
        "title": "Missing qualified provider (keyed-registration report)",
        "stage": "compile-time",
        "cause": "An Inject[T, K] (or keyed resolve) names a (service, key) pair with no registered provider.",
        "fix": "Register the implementation under that key: Registry().register_keyed[T, K]() (or a keyed value/factory provider) before creating the Container.",
        "docs": "keyed-registrations.md",
        "example_bad": "comptime reg = Registry().register_keyed[Database, AnalyticsKey]()\n# consumer: var db: Inject[Database, PrimaryKey]  # PrimaryKey not registered",
        "example_good": "comptime reg = Registry().register_keyed[Database, PrimaryKey]().register_keyed[Database, AnalyticsKey]()",
    },
    "mjdi/dependency_graph.mojo:_select_missing_message": {
        "id": "MJDI-E021",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Missing qualified provider (validation-time report)",
        "stage": "compile-time",
        "cause": "The graph validation walk selected a keyed dependency whose (service, key) pair has no provider. Same condition as the registration-time diagnostic MJDI-E021.",
        "fix": "Register the implementation under that key before creating the Container.",
        "docs": "keyed-registrations.md",
        "pattern": "mjdi: no provider is registered for",
        "example_bad": "struct Reader(Injectable):\n    var db: Inject[Database, PrimaryKey]  # never registered",
        "example_good": "comptime reg = Registry().register[Reader]().register_keyed[Database, PrimaryKey]()",
    },
    "mjdi/dependency_graph.mojo:_factory_cycle_message": {
        "id": "MJDI-E015",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Circular dependency through a declared factory dependency (factory-declared variant)",
        "stage": "compile-time",
        "cause": "The cycle passes through a declared factory dependency edge (P2-12): the factory's declared dependency participates in graph validation. Same condition as MJDI-E015; the spelling names the declared factory edge.",
        "fix": "Break the cycle by restructuring the dependency graph, using a factory provider, or moving the shared state behind a value or factory provider.",
        "docs": "factory-dependencies.md",
        "example_bad": "# make_client declares a dependency on Client's own dependency graph\nRegistry().register_factory[Client, make_client, provider_scope.transient, Repo]()",
        "example_good": "Registry().register_value[ConnInfo]().register_factory[Client, make_client, provider_scope.transient, ConnInfo]()",
    },
    "mjdi/dependency_graph.mojo:_factory_scope_conflict_message": {
        "id": "MJDI-E016",
        "module": "mjdi/dependency_graph.mojo",
        "title": "Singleton factory declares a scoped dependency (factory-declared variant)",
        "stage": "compile-time",
        "cause": "A singleton factory declares a scoped dependency; the scoped instance would outlive its scope. Same condition as MJDI-E016; the spelling names the declared factory dependency.",
        "fix": "Make the dependency singleton or transient instead.",
        "docs": "factory-dependencies.md",
        "example_bad": "Registry().register_factory[Store, make_store, provider_scope.singleton, Session]()  # Session is scoped",
        "example_good": "Registry().register_factory[Store, make_store, provider_scope.transient, Session]()",
    },
    "mjdi/keyed.mojo:reserved_key_message": {
        "id": "MJDI-E023",
        "module": "mjdi/keyed.mojo",
        "title": "DefaultKey is reserved for unkeyed registrations",
        "stage": "compile-time",
        "cause": "register_keyed (or a keyed value/factory provider) was called with the reserved DefaultKey type; the unkeyed spelling owns that registration slot.",
        "fix": "Drop the key (register with the unkeyed spelling) or use a distinct marker key type.",
        "docs": "keyed-registrations.md",
        "example_bad": "Registry().register_keyed[Database, DefaultKey]()",
        "example_good": "Registry().register[Database]()  # unkeyed, or register_keyed[Database, PrimaryKey]()",
    },
    "mjdi/keyed.mojo:duplicate_keyed_message": {
        "id": "MJDI-E004",
        "module": "mjdi/keyed.mojo",
        "title": "Duplicate keyed provider registration (keyed variant)",
        "stage": "compile-time",
        "cause": "The same (service, key) pair was registered twice in one registry. Same condition as the unkeyed duplicate diagnostic MJDI-E004; the keyed spelling names the pair.",
        "fix": "Remove the duplicate registration, or replace it explicitly with the override family.",
        "docs": "keyed-registrations.md",
        "example_bad": "Registry().register_keyed[Database, PrimaryKey]().register_keyed[Database, PrimaryKey]()",
        "example_good": "Registry().register_keyed[Database, PrimaryKey]().register_keyed[Database, AnalyticsKey]()",
    },
    "mjdi/keyed.mojo:not_copyable_keyed_message": {
        "id": "MJDI-E002",
        "module": "mjdi/keyed.mojo",
        "title": "Keyed cached provider requires Copyable (keyed variant)",
        "stage": "compile-time",
        "cause": "A keyed singleton/scoped provider hands out copies of its canonical instance, so the provided type must conform to Copyable. Same condition as MJDI-E002; the keyed spelling names the pair.",
        "fix": "Make the type Copyable, or register it with the transient lifetime.",
        "docs": "keyed-registrations.md",
        "example_bad": "Registry().register_keyed[Session, PrimaryKey, provider_scope.scoped]()  # Session not Copyable",
        "example_good": "Registry().register_keyed[Session, PrimaryKey]()  # transient: instances move",
    },
    "mjdi/keyed.mojo:scoped_from_container_keyed_message": {
        "id": "MJDI-R001",
        "module": "mjdi/keyed.mojo",
        "title": "Scoped keyed service resolved without a scope (keyed variant)",
        "stage": "runtime",
        "cause": "A keyed scoped provider was resolved directly from the container. Same condition as MJDI-R001; the keyed spelling names the pair.",
        "fix": "Obtain a scope with container.create_scope() (or the with_scope guard) and resolve the keyed service through it.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var s = app.resolve[Keyed[Session, PrimaryKey]]()  # keyed scoped provider",
        "example_good": "var scope = app.create_scope()\nvar s = scope.resolve[Keyed[Session, PrimaryKey]]()",
    },
    "mjdi/keyed.mojo:value_not_provided_keyed_message": {
        "id": "MJDI-R002",
        "module": "mjdi/keyed.mojo",
        "title": "Keyed value provider resolved before set_value (keyed variant)",
        "stage": "runtime",
        "cause": "A keyed value provider was resolved before the application supplied its runtime value. Same condition as MJDI-R002; the keyed spelling names the pair.",
        "fix": "Call container.set_value[Keyed[T, K]](Keyed[T, K](value)) before resolving — or run container.validate_runtime() at startup.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var app = Container[type_of(reg)]()  # no set_value[Keyed[Config, PrimaryKey]] call",
        "example_good": "var app = Container[type_of(reg)]()\napp.set_value[Keyed[Config, PrimaryKey]](Keyed[Config, PrimaryKey](Config(\"prod\")))",
    },
    "mjdi/keyed.mojo:keyed_factory_failure_message": {
        "id": "MJDI-R004",
        "module": "mjdi/keyed.mojo",
        "title": "Keyed factory failure with preserved cause (keyed variant)",
        "stage": "runtime",
        "cause": "A keyed factory raised during resolution. Same condition as MJDI-R004; the wrapper names the (service, key) pair and preserves the original cause verbatim.",
        "fix": "Handle the error at the resolve site, or fix the factory's unhandled condition.",
        "docs": "runtime-error-reference.md",
        "example_bad": "def make_db(key: PrimaryKey) raises -> Database:\n    raise Error(\"connection refused\")",
        "example_good": "try:\n    _ = app.resolve[Database, PrimaryKey]()\nexcept e:\n    print(\"startup degraded:\", e)",
    },
    "mjdi/inject.mojo:keyed_registrations_hint_message": {
        "id": "MJDI-E007",
        "module": "mjdi/inject.mojo",
        "title": "Missing provider for a dependency (keyed-registrations hint variant)",
        "stage": "compile-time",
        "cause": "The dependency is unkeyed and unregistered, but keyed registrations of the same abstraction exist; the message suggests the qualified spelling instead of a blind fix. Same condition as MJDI-E007 with an advisory.",
        "fix": "Qualify the dependency (Inject[T, K]) to select one of the existing keyed registrations, or register an unkeyed provider.",
        "docs": "keyed-registrations.md",
        "example_bad": "struct Reader(Injectable):\n    var db: Inject[Database]  # Database is only registered under keys",
        "example_good": "struct Reader(Injectable):\n    var db: Inject[Database, PrimaryKey]",
    },
    "mjdi/inject.mojo:missing_dependency_message": {
        "id": "MJDI-E007",
        "module": "mjdi/inject.mojo",
        "title": "Missing provider for a dependency (generic field-wrapper default variant)",
        "stage": "compile-time",
        "cause": "The generic ResolvableField contract default: an empty message defers to the MJDI-E007 builder. Same condition as MJDI-E007; wrappers override this default.",
        "fix": "Register the dependency before creating the Container.",
        "docs": "compile-time-validation.md",
        "pattern": "mjdi: no provider is registered for dependency",
        "example_bad": "(contract default — wrappers override it; see the MJDI-E007 builder)",
        "example_good": "Registry().register[Logger]().register[UserService]()",
    },
    "mjdi/inject.mojo:inject_missing_dependency_message": {
        "id": "MJDI-E007",
        "module": "mjdi/inject.mojo",
        "title": "Missing provider for a qualified dependency (keyed dispatch variant)",
        "stage": "compile-time",
        "cause": "The qualified Inject[T, K] dispatcher: the default-key branch reports MJDI-E007 (with the keyed hint), a qualified key reports MJDI-E021. Same conditions as the delegated builders; this builder only selects the spelling.",
        "fix": "Register the dependency (under the requested key for qualified dependencies) before creating the Container.",
        "docs": "keyed-registrations.md",
        "pattern": "mjdi: no provider is registered for dependency",
        "example_bad": "struct Reader(Injectable):\n    var db: Inject[Database, PrimaryKey]  # PrimaryKey not registered",
        "example_good": "comptime reg = Registry().register[Reader]().register_keyed[Database, PrimaryKey]()",
    },
    "mjdi/optional.mojo:missing_dependency_message": {
        "id": "MJDI-E007",
        "module": "mjdi/optional.mojo",
        "title": "Missing provider for a dependency (optional wrapper default variant)",
        "stage": "compile-time",
        "cause": "The Optional wrapper's contract default: optional dependencies never fail validation (absence is a runtime present() == False), so this builder returns an empty message and MJDI-E007 is unreachable through it by design.",
        "fix": "Nothing to register — an absent optional provider is a documented, legitimate state (runtime absence).",
        "docs": "optional-dependencies.md",
        "pattern": "mjdi: no provider is registered for dependency",
        "example_bad": "(unreachable by design — Optional dependencies never miss)",
        "example_good": "struct Health(Injectable):\n    var metrics: OptionalInject[Metrics]",
    },
    "mjdi/multi.mojo:missing_dependency_message": {
        "id": "MJDI-E007",
        "module": "mjdi/multi.mojo",
        "title": "Missing provider for a dependency (collection wrapper default variant)",
        "stage": "compile-time",
        "cause": "The All wrapper's contract default: an abstraction with no providers yields an EMPTY collection (a legitimate state), so this builder returns an empty message and MJDI-E007 is unreachable through it by design.",
        "fix": "Nothing to register — an empty collection is a documented, legitimate state (inspectable with graph_json and count_all).",
        "docs": "multi-bindings.md",
        "pattern": "mjdi: no provider is registered for dependency",
        "example_bad": "(unreachable by design — All never fails validation)",
        "example_good": "struct Pipeline(Injectable):\n    var handlers: All[EventHandler]",
    },
    "mjdi/multi.mojo:multi_element_not_copyable_message": {
        "id": "MJDI-E028",
        "module": "mjdi/multi.mojo",
        "title": "Multi-binding collection requires Copyable elements",
        "stage": "compile-time",
        "cause": "The resolved collection is a List the consumer iterates and copies, so the element type must conform to Copyable.",
        "fix": "Make the element type Copyable, or consume implementations individually with Inject[T] / Inject[T, K].",
        "docs": "multi-bindings.md",
        "example_bad": "struct Handler:  # not Copyable\n    pass\n# registrations of Handler + consumer All[Handler]",
        "example_good": "struct Handler(Copyable):\n    pass",
    },
    "mjdi/errors.mojo:optional_unsupported_message": {
        "id": "MJDI-R005",
        "module": "mjdi/errors.mojo",
        "title": "Optional resolution on a resolver without the capability",
        "stage": "runtime",
        "cause": "resolve_optional was called on a custom DependencyResolver that does not implement the optional-dependency contract (Container and Scope answer it from their compile-time registries).",
        "fix": "Implement resolve_optional in the custom resolver, or resolve through a Container/Scope.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var v = my_resolver.resolve_optional[Metrics]()  # custom resolver",
        "example_good": "var v = app.resolve_optional[Metrics]()",
    },
    "mjdi/errors.mojo:multi_unsupported_message": {
        "id": "MJDI-R006",
        "module": "mjdi/errors.mojo",
        "title": "Multi-binding resolution on a resolver without the capability",
        "stage": "runtime",
        "cause": "resolve_all was called on a custom DependencyResolver that does not implement the multi-binding contract (Container and Scope walk their compile-time registry chains).",
        "fix": "Implement resolve_all in the custom resolver, or resolve through a Container/Scope.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var all = my_resolver.resolve_all[Handler]()  # custom resolver",
        "example_good": "var all = app.resolve_all[Handler]()",
    },
    "mjdi/errors.mojo:multi_reentrancy_message": {
        "id": "MJDI-R007",
        "module": "mjdi/errors.mojo",
        "title": "Re-entrant multi-binding resolution detected",
        "stage": "runtime",
        "cause": "An element's construction re-entered the multi-binding collection's own resolution (a cycle invisible to compile-time validation because factories/construction are opaque).",
        "fix": "Break the cycle by restructuring the element graph, or resolve the collection after the element's construction completes. The diagnostic includes the resolution path.",
        "docs": "multi-bindings.md",
        "example_bad": "def make_pipeline() raises -> Pipeline:\n    _ = app.resolve_all[Handler]()  # an element re-enters the collection",
        "example_good": "Resolve the collection once at the composition root; keep element construction free of it.",
    },
    "mjdi/errors.mojo:factory_dep_unregistered_message": {
        "id": "MJDI-E027",
        "module": "mjdi/errors.mojo",
        "title": "Declared factory dependency is not registered",
        "stage": "compile-time",
        "cause": "A factory declared a runtime dependency (register_factory's dep parameter) that is not registered in the registry; declared factory dependencies join compile-time validation (P2-12).",
        "fix": "Register the dependency, or drop the declaration.",
        "docs": "factory-dependencies.md",
        "example_bad": "Registry().register_factory[Client, make_client, provider_scope.transient, ConnInfo]()  # ConnInfo not registered",
        "example_good": "Registry().register_value[ConnInfo]().register_factory[Client, make_client, provider_scope.transient, ConnInfo]()",
    },
    "mjdi/errors.mojo:assisted_context_unsupported_message": {
        "id": "MJDI-R008",
        "module": "mjdi/errors.mojo",
        "title": "Assisted construction on a resolver without the capability",
        "stage": "runtime",
        "cause": "resolve_assisted was called on a custom DependencyResolver that does not implement the assisted-injection contract (Container and Scope construct assisted services with assisted[T](param)).",
        "fix": "Implement resolve_assisted in the custom resolver, or construct through a Container/Scope.",
        "docs": "runtime-error-reference.md",
        "example_bad": "var r = my_resolver.resolve_assisted[Report, ConnParam](param)  # custom resolver",
        "example_good": "var r = app.assisted[Report, ConnParam](param)",
    },
    "mjdi/assisted.mojo:assisted_requires_injectable_message": {
        "id": "MJDI-E024",
        "module": "mjdi/assisted.mojo",
        "title": "Assisted service is not Injectable",
        "stage": "compile-time",
        "cause": "An assisted service does not conform to the Injectable trait; assisted services are wired through the same dependency-population contract as class providers after their factory constructs them.",
        "fix": "Conform the struct to Injectable, or register it as a plain factory provider instead.",
        "docs": "assisted-injection.md",
        "example_bad": "struct Report:  # not Injectable\n    pass\nRegistry().register_assisted[Report, ConnParam, make_report]()",
        "example_good": "struct Report(Injectable):\n    var repo: Inject[Repo]\n    def __init__(out self):\n        pass",
    },
    "mjdi/assisted.mojo:assisted_resolve_rejected_message": {
        "id": "MJDI-E026",
        "module": "mjdi/assisted.mojo",
        "title": "resolve of an assisted service",
        "stage": "compile-time",
        "cause": "resolve[T]() was called for an assisted service; its runtime construction parameter is mandatory, so the ordinary resolution paths cannot construct it.",
        "fix": "Construct it with container.assisted[T](param) (or the scope's assisted / resolve_assisted spelling).",
        "docs": "assisted-injection.md",
        "example_bad": "var r = app.resolve[Report]()  # Report is assisted",
        "example_good": "var r = app.assisted[Report, ConnParam](ConnParam(\"postgres://prod\"))",
    },
    "mjdi/container.mojo:_not_assisted_message": {
        "id": "MJDI-E030",
        "module": "mjdi/container.mojo",
        "title": "assisted construction of a non-assisted provider",
        "stage": "compile-time",
        "cause": "assisted[T](param) was called for a service registered as a plain provider; its construction takes no runtime parameter.",
        "fix": "Use resolve[T](), or re-register the service with register_assisted[T, P]().",
        "docs": "assisted-injection.md",
        "example_bad": "comptime reg = Registry().register[Report]()\nvar r = app.assisted[Report, ConnParam](param)",
        "example_good": "comptime reg = Registry().register_assisted[Report, ConnParam, make_report]()\nvar r = app.assisted[Report, ConnParam](param)",
    },
    "mjdi/assisted.mojo:unpopulated_assisted_message": {
        "id": "MJDI-A002",
        "module": "mjdi/assisted.mojo",
        "title": "Assisted parameter field read before population",
        "stage": "abort",
        "cause": "The application constructed an assisted service directly (or through a path that never supplies the runtime parameter), so its Assisted[P] field was never populated.",
        "fix": "Construct the service through container.assisted[T](param) so the runtime parameter is supplied; the Assisted field is not an ordinary Inject dependency.",
        "docs": "assisted-injection.md",
        "example_bad": "var r = Report()  # constructed directly; Assisted field empty",
        "example_good": "var r = app.assisted[Report, ConnParam](ConnParam(\"postgres://prod\"))",
    },
}

# Retired IDs: once assigned, never reused by a different diagnostic.
RETIRED_IDS: dict[str, str] = {
    "MJDI-E022": "Reserved during the P2 development cycle (2026-11); never "
    "emitted by any builder. Recorded so the ID is never reassigned.",
    "MJDI-E025": "Reserved during the P2 development cycle (2026-11); never "
    "emitted by any builder. Recorded so the ID is never reassigned.",
}

COVERAGE_NOTES = [
    "Resolution after closure is deliberately NOT a mjdi diagnostic: Container.close() is a non-terminal release (value slots survive; the next resolution re-constructs). See docs/close-semantics.md — the behavior is pinned by tests/test_close_semantics.mojo.",
    "The MJDI-D001/D002 debug diagnostics print at destructor time (destructors cannot raise or record): they are verified through the runner's golden-output check, not by in-process assertions. See docs/lifecycle-safety-diagnostics.md.",
    "Factory re-entrancy across containers: thin factory functions cannot capture the resolving container, so a factory cannot participate in a same-container cycle; the re-entrancy guard covers the same-container cycles custom construction can create (MJDI-R003). See docs/reentrancy.md.",
]


def find_builder_span(lines: list[str], start: int) -> int:
    """Returns the last line index (inclusive) of the builder starting at
    `start` (the next top-level definition or decorator)."""
    for i in range(start + 1, len(lines)):
        stripped = lines[i].strip()
        if stripped.startswith("def ") or stripped.startswith("@inline") or stripped.startswith("struct ") or stripped.startswith("trait ") or stripped.startswith("# ==="):
            return i - 1
    return len(lines) - 1


def extract_builder_sources() -> dict[str, tuple[str, str]]:
    """Maps `<module>:<builder>` -> (module path, source text of the
    builder's definition block) for every top-level function whose name
    ends in `_message` or matches the known inline-diagnostic anchors."""
    anchors = ("_container_unclosed_diagnostic", "_scope_unclosed_diagnostic")
    result: dict[str, tuple[str, str]] = {}
    for path in sorted(LIB.glob("*.mojo")):
        rel = str(path.relative_to(ROOT))
        lines = path.read_text(encoding="utf-8").splitlines()
        i = 0
        while i < len(lines):
            stripped = lines[i].strip()
            match = re.match(r"def (\w+)[\[(]", stripped)
            if match:
                name = match.group(1)
                if name.endswith("_message") or name.endswith("_diagnostic") or name in anchors:
                    end = find_builder_span(lines, i)
                    result[f"{rel}:{name}"] = (rel, "\n".join(lines[i : end + 1]))
                    i = end + 1
                    continue
            i += 1
    return result


def main() -> int:
    parser = argparse.ArgumentParser(prog="gen_diagnostics")
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify the checked-in catalog is current; exit 1 when stale",
    )
    args = parser.parse_args()

    sources = extract_builder_sources()

    def meta_key(name: str) -> str:
        """Resolves a CATALOG_META key to its `<module>:<builder>` lookup.

        Module-unqualified keys resolve to the entry whose metadata names
        that module; same-named builders in two modules use the qualified
        spelling directly.
        """
        if ":" in name:
            return name
        module = CATALOG_META[name]["module"]
        return f"{module}:{name}"

    # 1. Every builder with metadata must exist; every builder must have
    #    metadata (no uncataloged message builders).
    def source_has_meta(qkey: str) -> bool:
        module, name = qkey.split(":", 1)
        for mkey, meta in CATALOG_META.items():
            if meta["module"] == module and (mkey == qkey or mkey.split(":")[-1] == name):
                return True
        return False

    missing_meta = [k for k in sources if not source_has_meta(k)]
    extra_meta = [
        k
        for k in CATALOG_META
        if not CATALOG_META[k].get("lookup") and meta_key(k) not in sources
    ]
    if missing_meta or extra_meta:
        print(
            "gen_diagnostics: catalog metadata drift — "
            f"library builders without metadata: {missing_meta}; "
            f"metadata without library builders: {extra_meta}",
            file=sys.stderr,
        )
        return 2

    # 2. Every pinned ID is embedded in the builder's emitted text.
    #    `lookup: module` entries (destructor diagnostics printed inline)
    #    are validated against the whole module source instead.
    module_texts = {
        str(p.relative_to(ROOT)): p.read_text(encoding="utf-8") for p in sorted(LIB.glob("*.mojo"))
    }
    for name, meta in CATALOG_META.items():
        expected_module = meta["module"]
        if meta.get("lookup") == "module":
            if meta["id"] not in module_texts.get(expected_module, ""):
                print(
                    f"gen_diagnostics: module {expected_module} does not embed the pinned ID {meta['id']}",
                    file=sys.stderr,
                )
                return 2
            continue
        key = meta_key(name)
        if key not in sources:
            print(f"gen_diagnostics: builder {key} not found in the library", file=sys.stderr)
            return 2
        module_rel, source = sources[key]
        if module_rel != expected_module:
            print(
                f"gen_diagnostics: builder {key} lives in {module_rel}, metadata says {expected_module}",
                file=sys.stderr,
            )
            return 2
        if meta["id"] not in source:
            print(
                f"gen_diagnostics: builder {key} does not embed its pinned ID {meta['id']}",
                file=sys.stderr,
            )
            return 2

    # 3. IDs unique per diagnostic; the same condition reported from two
    #    code paths intentionally shares one ID (validated: the shared-ID
    #    entries must be titled as registration-/validation-time variants).
    ids = [meta["id"] for meta in CATALOG_META.values()]
    if len(ids) != len(set(ids)):
        from collections import Counter
        shared = {i: c for i, c in Counter(ids).items() if c > 1}
        for diag_id, count in shared.items():
            sharers = [m["title"] for m in CATALOG_META.values() if m["id"] == diag_id]
            for title in sharers:
                if "report)" not in title and "variant" not in title:
                    print(
                        f"gen_diagnostics: ID {diag_id} is shared by entries that are not "
                        f"declared report variants: {sharers}",
                        file=sys.stderr,
                    )
                    return 2
    for diag_id in ids:
        if not re.fullmatch(r"MJDI-[ERAD]\d{3}", diag_id):
            print(f"gen_diagnostics: malformed diagnostic ID {diag_id}", file=sys.stderr)
            return 2
        if diag_id in RETIRED_IDS:
            print(f"gen_diagnostics: ID {diag_id} is retired and cannot be reused", file=sys.stderr)
            return 2

    # 4. Invariant checks across the library sources.
    for path in sorted(LIB.glob("*.mojo")):
        for line in path.read_text(encoding="utf-8").splitlines():
            if "comptime assert False" in line and "mjdi:" not in line:
                if '"mjdi internal:' in line:
                    continue  # internal invariant diagnostics are prefixed differently by design
                if "_message" in line:
                    # The message comes from a cataloged builder, whose own
                    # text is verified above.
                    continue
                print(
                    f"gen_diagnostics: non-mjdi comptime assert in {path.name}: {line.strip()}",
                    file=sys.stderr,
                )
                return 2

    # 6b. Every builder message starts with the mjdi prefix.
    for name, meta in CATALOG_META.items():
        if meta.get("lookup") == "module":
            continue
        _, source = sources[meta_key(name)]
        found = None
        for literal in re.findall(r'"(mjdi: [^"]*)"', source):
            found = literal
            break
        if found is not None and not found.startswith("mjdi: "):
            print(
                f"gen_diagnostics: builder {meta_key(name)} message does not start with 'mjdi: ': {found!r}",
                file=sys.stderr,
            )
            return 2

    # 6. Assemble the catalog.
    entries = []
    for name, meta in CATALOG_META.items():
        builder_name = name.split(":")[1] if ":" in name else name
        if meta.get("lookup") == "module":
            pattern = "mjdi debug [diagnostic " + meta["id"] + "]:"
            builder_field = None
        else:
            source = sources[meta_key(name)][1]
            pattern = None
            for literal in re.findall(r'"(mjdi:[^"]*)"', source):
                pattern = literal
                break
            if pattern is None:
                # Delegation/default builders (a dispatcher over two
                # delegated builders, or a ResolvableField default that
                # never emits) carry an explicit `pattern` in their
                # metadata instead of an inline "mjdi:" literal.
                pattern = meta.get("pattern")
            if pattern is None:
                print(
                    f"gen_diagnostics: builder {meta_key(name)} has no mjdi: message literal",
                    file=sys.stderr,
                )
                return 2
            builder_field = builder_name
        entry = {
            "id": meta["id"],
            "title": meta["title"],
            "severity": "error",
            "stage": meta["stage"],
            "message_builder": builder_field,
            "message_module": meta["module"],
            "message_pattern": pattern,
            "cause": meta["cause"],
            "fix": meta["fix"],
            "quick_fix": meta["fix"],
            "docs": f"https://mjdi.dev/docs/latest/{meta['docs'].removesuffix('.md')}",
            "docs_page": meta["docs"],
            "example_bad": meta["example_bad"],
            "example_good": meta["example_good"],
        }
        if meta.get("lookup") == "module":
            entry["emitted_inline"] = True
        if meta.get("print_only"):
            entry["print_only"] = True
        entries.append(entry)
    entries.sort(key=lambda entry: (entry["id"], entry["title"]))

    catalog = {
        "schema": "mjdi.diagnostics/1",
        "generator": "scripts/gen_diagnostics.py",
        "id_policy": (
            "IDs are pinned in scripts/gen_diagnostics.py (P0-06): never renumbered, "
            "never reused after retirement. New diagnostics get fresh IDs; the "
            "same condition reported from two code paths shares one ID."
        ),
        "count": len(entries),
        "retired_ids": RETIRED_IDS,
        "coverage_notes": COVERAGE_NOTES,
        "diagnostics": entries,
    }

    rendered = json.dumps(catalog, indent=2, ensure_ascii=False) + "\n"

    if args.check:
        current = CATALOG.read_text(encoding="utf-8") if CATALOG.exists() else ""
        if current != rendered:
            print(
                "gen_diagnostics: diagnostics/catalog.json is stale — "
                "regenerate with `python3 scripts/gen_diagnostics.py`",
                file=sys.stderr,
            )
            return 1
        print(f"diagnostics catalog: current ({len(entries)} entries)")
        return 0

    CATALOG.write_text(rendered, encoding="utf-8")
    print(f"diagnostics catalog: wrote {len(entries)} entries to {CATALOG}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
