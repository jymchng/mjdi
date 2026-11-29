# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# `Container[registry]` — the runtime dependency injection container.
#
# The container is specialized by the compile-time registry: provider lookup,
# validation, and construction dispatch are resolved at compile time, while
# the container owns the runtime state (value slots, singleton caches, and
# scoped-instance storage live inside the registry-chain instance it holds).
#
#     comptime app_registry = (
#         Registry()
#         .register[UserRepository]()
#         .register[UserService]()
#     )
#
#     var app = Container[app_registry]()
#     var service = app.resolve[UserService]()
#
# v0.8.0 adds three comptime switches (all defaulted, so `Container[reg]`
# keeps its existing meaning):
#
# - `traced: Bool = False` — lifecycle event tracing (P1-15). Only the
#   `traced=True` specialization records events; the trace calls compile
#   away entirely otherwise. Read events with `trace_report()` /
#   `trace_count()` / `trace_event(i)`.
# - `collect_stats: Bool = False` — cache statistics (P1-16): hits,
#   misses, constructions, insertions, releases, factory runs, scope
#   creations. Read with `stats_snapshot()` / `stats_report()`;
#   `reset_stats()` clears them.
# - `reentrancy_guard: Bool = True` — runtime detection of recursive
#   resolution (P1-20), the cycles compile-time graph validation cannot
#   see (factory-mediated cycles). The guard costs one flag check and a
#   stack push/pop per resolution; disable it only when you have proven
#   your graph acyclic and need the last few nanoseconds.
# - `debug_tracking: Bool = False` — lifecycle-safety tracking (P0-03):
#   records cache insertions and releases in a `DebugLog` (read through
#   `debug_report()`), and prints one actionable diagnostic (MJDI-D001 /
#   MJDI-D002) when the container/scope is dropped without its explicit
#   release call while cached instances still exist. Disabled by default;
#   the default specialization is byte-for-byte unchanged.
#
# New runtime-observation methods (P1-06/P1-07): `missing_values()`,
# `value_inventory()`, and `validate_runtime()` — they inspect value slots
# and container preconditions only; they never construct services or run
# factories. Compile-time graph validation remains the primary validation
# mechanism.
#

from .dependency_graph import validate_registry
from .annotations import is_linear
from .dependency_scanner import populate_inject_fields
from .errors import (
    linear_no_provider_message,
    multi_reentrancy_message,
    reentrancy_detected_message,
    resolve_requires_annotation_message,
    type_name,
)
from .linear import LinearService
from .injectable import Injectable
from .lifecycle import InjectableLifecycle
from .observability import CacheStats, DebugLog, RuntimeValidation, TraceLog
from .provider import ProviderContext, provider_kind
from .registry import (
    ProviderChain,
    RuntimeChain,
    chain_count_base,
    chain_kind_of_disc,
    chain_node_count,
    chain_provide,
    chain_provide_all_into,
    chain_provide_assisted,
    chain_provides,
    chain_service_index,
)

from std.collections import Array, List


struct Container[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](ProviderContext, Defaultable):
    """A runtime DI container specialized for the compile-time registry.

    - `resolve[T]()`: type-based resolution for any registered type. Two
      overloads: movable services resolve by value; linear services
      (annotated `@__annotation(mjdi_linear)`, conforming to
      `LinearService`) are lent to exactly one visitor through
      `resolve[T](visitor)` and destroyed explicitly.
    - `set_value[T](value)`: supplies the runtime value for a value
      provider (the compile-time registry only records the kind).
    - `create_scope()`: opens a scope for scoped-lifetime providers.
    - `missing_values()` / `value_inventory()` / `validate_runtime()`:
      runtime configuration inspection (no construction, no factories).
    - `close()`: releases cached canonical instances (with `pre_destruct`
      notification for lifecycle-aware services). Idempotent: repeated
      calls release nothing (no double destruction); resolution after
      close re-constructs; value slots survive. See
      `docs/close-semantics.md` for the full contract.
    - `debug_report()` / `was_closed()`: the P0-03 lifecycle-safety
      surface (meaningful in the `debug_tracking=True` specialization).
    """

    var _registry: Self.registry
    var _trace: TraceLog[256]
    var _stats: CacheStats
    var _debug: DebugLog[64]
    var _closed: Bool
    var _guard_enabled: Bool
    var _resolution_active: List[Bool]
    var _resolution_path: Array[Int, 32]
    var _resolution_depth: Int
    var _multi_active: List[String]

    def __init__(out self):
        """Validates the dependency graph, then builds the runtime state."""
        validate_registry[Self.registry]()
        self._registry = Self.registry()
        self._trace = TraceLog[256]()
        self._stats = CacheStats()
        self._debug = DebugLog[64]()
        self._closed = False
        # The guard state is runtime-driven: `Self.reentrancy_guard` is
        # folded into a plain flag once (a Self-referencing comptime-if in
        # the resolution path can mis-evaluate in deeply nested
        # instantiation contexts on the target compiler; a runtime flag
        # never does), and the flag array is only built when the guard is
        # on — the unguarded specialization carries no extra state.
        self._guard_enabled = Self.reentrancy_guard
        self._resolution_active = List[Bool]()
        if self._guard_enabled:
            comptime active_count = chain_node_count[Self.registry]()
            # One allocation up front (reserve), then plain stores: the
            # flag array is the per-resolution guard's only state.
            self._resolution_active.reserve(active_count)
            for _ in range(active_count):
                self._resolution_active.append(False)
        self._resolution_path = Array[Int, 32](uninitialized=True)
        for i in range(32):
            self._resolution_path[i] = 0
        self._resolution_depth = 0
        # Multi-binding re-entrancy tracking (P2-03): the base-type names
        # whose collections are currently being resolved — the runtime
        # guard for cycles compile-time validation cannot see (an
        # element's construction re-entering its own collection).
        self._multi_active = List[String]()

    # ===-------------------------------------------------------------------===#
    # Resolution
    # ===-------------------------------------------------------------------===#

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        """Resolves `T` according to its registered provider.

        Missing providers are rejected at compile time. Scoped providers
        must be resolved through a Scope (also rejected at compile time).
        The `Movable & Deinitable` trait bounds route `LinearService`
        conformers to the visitor overload below — a linear service opts
        out of `Movable` (it cannot be copied or moved), so it never
        matches this value-returning overload: handing it out by value
        would require a move and would skip the explicit destruction the
        linear contract demands.

        When the re-entrancy guard is enabled (the default) and `T` is
        already being resolved higher on this container's call stack, the
        resolution is rejected at runtime with the re-entrancy diagnostic
        (factory-mediated cycles are invisible to compile-time validation
        because the recursion happens in factory code).
        """
        comptime if not chain_provides[Self.registry, T]():
            comptime assert False, _no_provider_message[T]()
        # Index-based cross-check: a service whose computed index is out
        # of the chain's bounds is not registered at all (the provides
        # query routes through the safe free-function dispatch, but
        # comptime condition evaluation can degrade in deeply nested
        # instantiation contexts on the target compiler — this check
        # turns any such miss into the same user-facing diagnostic).
        comptime idx = chain_service_index[Self.registry, T]()
        comptime active_size = chain_node_count[Self.registry]()
        comptime if idx >= active_size:
            comptime assert False, _no_provider_message[T]()
        if not self._guard_enabled:
            return chain_provide[T, Self, Self.registry](self)
        if self._resolution_active[idx]:
            raise Error(
                reentrancy_detected_message[T](
                    self._render_resolution_path()
                    + String(" -> ")
                    + type_name[T]()
                )
            )
        self._resolution_active[idx] = True
        if self._resolution_depth < 32:
            self._resolution_path[self._resolution_depth] = idx
            self._resolution_depth += 1
        try:
            var instance = chain_provide[T, Self, Self.registry](self)
            self._resolution_active[idx] = False
            if self._resolution_depth > 0:
                self._resolution_depth -= 1
            return instance^
        except e:
            self._resolution_active[idx] = False
            if self._resolution_depth > 0:
                self._resolution_depth -= 1
            raise e

    def _render_resolution_path(self) -> String:
        """Renders the active resolution path (`A -> B -> C`) for the
        re-entrancy diagnostic (tracked indices are resolved to names
        through the registry chain; the cold path never runs on healthy
        graphs)."""
        var out = String("")
        for i in range(self._resolution_depth):
            if out.byte_length() > 0:
                out += String(" -> ")
            out += self._registry.service_name_at(self._resolution_path[i])
        return out

    # ===-------------------------------------------------------------------===#
    # Optional dependencies (P2-04)
    # ===-------------------------------------------------------------------===#

    def resolve_optional[T: Movable & Deinitable](mut self) raises -> Optional[T]:
        """Resolves `T` when the registry provides it; `None` otherwise.

        The provider's existence is decided at compile time for this
        container's registry — an absent provider compiles to a plain
        `None` return with no runtime probing. A present provider
        resolves through its ordinary path: construction failures
        propagate unchanged (optional never hides failures; only
        absence is optional).
        """
        comptime if chain_provides[Self.registry, T]():
            return Optional[T](self.resolve[T]())
        return Optional[T](None)

    # ===-------------------------------------------------------------------===#
    # Multi-bindings (P2-03)
    # ===-------------------------------------------------------------------===#

    def resolve_all[T: Movable & Deinitable](mut self) raises -> List[T]:
        """Returns every implementation of `T` the registry declares, in
        registration order.

        Membership is statically known (the registry chain is a
        compile-time type); each element resolves through its own
        provider and lifetime (transient elements fresh; cached elements
        as copies of their canonical instances). An abstraction with no
        providers yields an empty collection — inspect the membership
        with `count_all[T]()` or the graph export instead of guessing.
        """
        var out = List[T]()
        if self._guard_enabled:
            comptime name = type_name[T]()
            for active in self._multi_active:
                if active == name:
                    raise Error(
                        multi_reentrancy_message[T](
                            name + String(" -> <element> -> ") + name
                        )
                    )
            self._multi_active.append(name)
            try:
                chain_provide_all_into[Self.registry, T, Self](self, out)
                _ = self._multi_active.pop()
                return out^
            except e:
                _ = self._multi_active.pop()
                raise e
        chain_provide_all_into[Self.registry, T, Self](self, out)
        return out^

    def count_all[T: Movable & Deinitable](self) -> Int:
        """The number of implementations of `T` the registry declares
        (compile-time membership — multi-binding introspection without
        resolving anything)."""
        return chain_count_base[Self.registry, T]()

    # ===-------------------------------------------------------------------===#
    # Assisted injection (P2-07)
    # ===-------------------------------------------------------------------===#

    def assisted[T: Movable & Deinitable, P: Movable & Deinitable](mut self, var param: P) raises -> T:
        """Constructs the assisted service `T` with runtime parameter
        `param`.

        `T` must be registered with `register_assisted[T, P]` (a compile
        error otherwise, MJDI-E030 when the service is registered as a
        non-assisted provider, MJDI-E011 when it is not registered at
        all). Its `Inject` fields resolve through this container
        (compile-time validated like any class provider); its single
        `Assisted[P]` field receives `param`. Assisted services are
        transient: the constructed instance is owned by the caller.
        """
        comptime if not chain_provides[Self.registry, T]():
            comptime assert False, _no_provider_message[T]()
        comptime if chain_kind_of_disc[Self.registry, T]() != (
            provider_kind.assisted_provider._get_enum_discriminant()
        ):
            comptime assert False, _not_assisted_message[T]()
        comptime if Self.traced:
            self._record_event("construct", type_name[T](), "assisted construction (parameter supplied)")
        comptime if Self.collect_stats:
            self._stats.constructions += 1
        return chain_provide_assisted[Self.registry, T, P, Self](self, param^)

    def resolve_assisted[T: Movable & Deinitable, P: Movable & Deinitable](
        mut self, var param: P
    ) raises -> T:
        """The `DependencyResolver.resolve_assisted` capability: constructs
        the assisted service `T` with the runtime parameter `param` — the
        same compile-time-validated path as `assisted[T](param)`."""
        return self.assisted[T, P](param^)

    # ===-------------------------------------------------------------------===#
    # Linear services (the visitor overload of resolve)
    # ===-------------------------------------------------------------------===#

    def resolve[T: LinearService](
        mut self,
        visitor: def(T) raises thin,
    ) raises:
        """Resolves the linear service `T` by lending it to `visitor`
        exactly once.

        Linear services (annotated `@__annotation(mjdi_linear)`,
        conforming to `LinearService`, registered through the linear
        overload of `register`) cannot be copied, moved, or cached, so the
        value-returning overload of `resolve` cannot apply. This overload
        constructs the instance in place, passes it to the visitor as a
        borrowed reference, and — immediately after the visitor returns —
        invokes the service's `destroy(deinit self)` method, which is the
        only sanctioned release path for a linear type.

        Overload resolution does the type checking: a type that does not
        conform to `LinearService` never matches this overload (its trait
        bound rejects it), and a `LinearService` conformer without the
        `mjdi_linear` annotation is rejected by the compile-time assert
        below. The visitor is a thin (capture-free) function taking the
        service by the default immutable-borrow argument convention; it can
        read the service and call its methods but cannot transfer it.
        """
        comptime assert is_linear[T](), resolve_requires_annotation_message[T]()
        comptime if not Self.registry.provides_any[T]():
            comptime assert False, linear_no_provider_message[T]()
        comptime if Self.collect_stats:
            self._stats.constructions += 1
        comptime if Self.traced:
            self._record_event("construct", type_name[T](), "linear service constructed in place")
        var instance = T(self)
        try:
            visitor(instance)
        except e:
            comptime if Self.traced:
                self._record_event("linear-destroy", type_name[T](), "error-path cleanup")
            instance^.destroy()
            raise e
        comptime if Self.traced:
            self._record_event("linear-destroy", type_name[T](), "single use finished")
        instance^.destroy()

    # ===-------------------------------------------------------------------===#
    # Runtime values for value providers
    # ===-------------------------------------------------------------------===#

    def set_value[T: Movable & Deinitable](mut self, var value: T) raises:
        """Stores the runtime value for the value provider of `T`."""
        comptime if not Self.registry.provides[T]():
            comptime assert False, _unregistered_value_message[T]()
        comptime if Self.registry.kind_of[T]()._get_enum_discriminant() != provider_kind.value_provider._get_enum_discriminant():
            comptime assert False, _not_value_provider_message[T]()
        comptime if Self.traced:
            self._record_event("value-set", type_name[T](), "value slot configured")
        self._registry.fill_slot[T](value^)

    def has_value[T: Movable & Deinitable](self) -> Bool:
        """True when a value has been supplied for `T`."""
        return self._registry.slot_filled[T]()

    # ===-------------------------------------------------------------------===#
    # Value-provider inventory and runtime validation (P1-06 / P1-07)
    # ===-------------------------------------------------------------------===#

    def value_inventory(self) -> String:
        """The value-provider inventory: every registered value provider
        with its set/MISSING status (in registration order).

        Inspecting the inventory never constructs services and never runs
        factories — it reads value slots only.
        """
        var report = String("")
        _ = self._registry.describe_value_slots(report)
        if report.byte_length() == 0:
            return String("(no value providers registered)")
        return report

    def missing_values(self) -> String:
        """The registered-but-unset value providers (the empty string when
        every value is supplied).

        Use this before resolving application services so missing runtime
        values are reported up front, with type information, instead of
        surfacing as resolution errors mid-construction.
        """
        var report = String("")
        var missing = self._registry.describe_value_slots(report)
        if missing == 0:
            return String("")
        return String("missing runtime values (") + String(missing) + String("):\n") + report

    def missing_value_count(self) -> Int:
        """The number of registered value providers whose value is unset."""
        var report = String("")
        return self._registry.describe_value_slots(report)

    def validate_runtime(self) -> RuntimeValidation:
        """Checks runtime preconditions without doing application work.

        Verified conditions (all inspectable without construction):
        - every registered value provider has its runtime value set
          (missing values are reported with their type names);
        - no resolution is currently in progress (a resolution in progress
          means `validate_runtime` was called from inside a factory or a
          `post_construct` hook — invalid runtime state for startup
          validation).

        Deliberately NOT checked: anything requiring service construction
        or factory execution (compile-time graph validation already
        guarantees the graph itself — see
        `docs/compile-time-validation.md`). See `docs/runtime-validation.md`
        for the complete compile-time/runtime split.
        """
        var report = String("")
        var missing = self._registry.describe_value_slots(report)
        var problems = 0
        if missing > 0:
            problems += missing
            report = String("missing runtime values:\n") + report
        if self._resolution_depth > 0:
            problems += 1
            report += String("a resolution is in progress (called from inside a factory or post_construct?)\n")
        return RuntimeValidation(problems == 0, problems, report)

    # ===-------------------------------------------------------------------===#
    # Release, tracing, and statistics
    # ===-------------------------------------------------------------------===#

    def close(mut self) -> None:
        """Releases every instance cached in this container.

        The canonical instances of cached providers (singletons, and the
        container-side caches of alias providers) are dropped and will be
        re-constructed on the next resolution. Value slots survive
        (configuration, not lifecycle state — the same rule as
        `Scope.close_scope`).

        Exactly-once semantics: each cached canonical instance receives at
        most one `pre_destruct` call per cached lifetime — the slot is
        emptied together with the release, so a repeated `close()` finds
        only empty slots and releases nothing. `close()` is therefore
        idempotent at the cache level and can never double-destroy.

        Lifecycle: cached instances whose type conforms to
        `InjectableLifecycle` receive `pre_destruct` immediately before the
        release, while they are still fully usable. Dropping the container
        without `close()` releases cached instances through Mojo's ordinary
        deinitialization — no lifecycle notification.

        Observability: with tracing enabled, a `pre-destruct` event is
        recorded per released canonical instance (in release order) and a
        `container-close` event afterwards; with statistics enabled, the
        release count is added to `releases`; with debug tracking enabled,
        the released names are recorded in the debug log (see
        `debug_report()`).
        """
        comptime if Self.traced or Self.collect_stats or Self.debug_tracking:
            var released_names = List[String]()
            var released = self._registry.collect_cached_services(released_names)
            comptime if Self.collect_stats:
                self._stats.releases += released
            comptime if Self.traced:
                for name in released_names:
                    self._record_event("pre-destruct", name, "cached canonical instance released")
                self._record_event_dynamic("container-close", "", String(released) + String(" cached instances released"))
            comptime if Self.debug_tracking:
                for name in released_names:
                    self._debug.record("release", name, "cached canonical instance released by close()")
                self._debug.record("container-close", "", String(released) + String(" cached instances released"))
        self._registry.clear_slots()
        self._closed = True

    def was_closed(self) -> Bool:
        """True once `close()` has run on this container.

        The flag is informational (P0-04): resolution after close remains
        valid and re-constructs — mjdi's close is a non-terminal release,
        not a shutdown.
        """
        return self._closed

    def debug_report(self) -> String:
        """The lifecycle-safety tracking report (empty when untracked).

        Records cache insertions and releases in registration order of
        occurrence. Unclosed-resource diagnostics are printed at drop
        time (MJDI-D001/D002) rather than recorded here, because the log
        dies with its owner.
        """
        comptime if not Self.debug_tracking:
            return String("")
        return self._debug.format()

    def debug_count(self) -> Int:
        """The number of recorded debug-tracking entries (0 when untracked)."""
        comptime if not Self.debug_tracking:
            return 0
        return self._debug.count()

    def __deinit__(deinit self):
        """Destructor-time unclosed-resource diagnostic (P0-03).

        Only the `debug_tracking=True` specialization observes the drop;
        when the container was never closed and cached instances still
        exist, one actionable diagnostic is printed (MJDI-D001). The
        diagnostic cannot be raised or recorded — destructors can only
        print — and it states the verified consequence: the cached
        instances were released by Mojo's ordinary deinitialization and
        their `pre_destruct` hooks did NOT run.
        """
        comptime if Self.debug_tracking:
            if not self._closed:
                var names = List[String]()
                var cached = self._registry.collect_cached_services(names)
                if cached > 0:
                    var listing = String("")
                    for name in names:
                        listing += String("    - ") + name + String("\n")
                    print(
                        "mjdi debug [diagnostic MJDI-D001]: Container dropped without close() "
                        "while " + String(cached) + " cached instance(s) exist:"
                    )
                    print(listing, end="")
                    print(
                        "    The cached instances were released by Mojo's ordinary deinitialization;"
                    )
                    print(
                        "    their pre_destruct hooks did NOT run. Call close() (or use the "
                        "with_container guard) when your services declare lifecycle hooks."
                    )

    def trace_report(self) -> String:
        """The formatted lifecycle trace (empty when not traced)."""
        return self._trace.format()

    def trace_count(self) -> Int:
        """The number of recorded lifecycle events."""
        return self._trace.count()

    def trace_event(self, index: Int) -> String:
        """The formatted event at `index` (asserts on out-of-range)."""
        return self._trace.event(index)

    def trace_overflowed(self) -> Bool:
        """True when the trace log was truncated (events dropped)."""
        return self._trace.overflowed()

    def stats_snapshot(self) -> CacheStats:
        """A copy of the cache-statistics counters (all zeros unless the
        `collect_stats=True` specialization is used)."""
        return self._stats.copy()

    def stats_report(self) -> String:
        """The cache-statistics counters as one deterministic line."""
        return self._stats.format()

    def reset_stats(mut self) -> None:
        """Clears the cache-statistics counters (trace log unaffected)."""
        self._stats = CacheStats()

    @inline(.always)
    def _record_event(mut self, kind: StaticString, service: String, detail: StaticString) -> None:
        """Records one lifecycle event (compiled out when not traced)."""
        comptime if Self.traced:
            self._trace.record(String(kind), service, String(detail))

    @inline(.always)
    def _record_event_dynamic(mut self, kind: StaticString, service: String, detail: String) -> None:
        """Records one lifecycle event with a runtime-built detail string."""
        comptime if Self.traced:
            self._trace.record(String(kind), service, detail)

    # ===-------------------------------------------------------------------===#
    # Scopes
    # ===-------------------------------------------------------------------===#

    def create_scope(mut self, name: String) raises -> Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]:
        """Opens a NAMED resolution scope (P2-10): the name is diagnostics
        and tracing metadata for correlating scope lifetimes with units
        of work (see the unnamed overload for the scope semantics)."""
        comptime if Self.traced:
            self._record_event_dynamic("scope-create", name, "named scope opened with mirrored value slots")
        comptime if Self.debug_tracking:
            self._debug.record("scope-create", name, "named scope opened with mirrored value slots")
        comptime if Self.collect_stats:
            self._stats.scope_creations += 1
        var scope = Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]()
        scope._name = name
        self._registry.mirror_value_slots(scope._registry)
        return scope^

    def create_scope(mut self) raises -> Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]:
        """Opens a resolution scope for scoped-lifetime providers.

        The value slots configured on this container are copied into the
        scope, so value-provided dependencies resolve identically inside
        the scope. Later `set_value` calls on the container do not affect
        existing scopes.

        The scope inherits this container's tracing, statistics,
        re-entrancy-guard, and debug-tracking configuration. Scopes are
        independent release owners: closing the container does not close
        scopes created from it, and there is no nested-scope construct
        (`Scope` has no `create_scope` of its own).
        """
        comptime if Self.traced:
            self._record_event("scope-create", "", "scope opened with mirrored value slots")
        comptime if Self.debug_tracking:
            self._debug.record("scope-create", "", "scope opened with mirrored value slots")
        comptime if Self.collect_stats:
            self._stats.scope_creations += 1
        var scope = Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]()
        self._registry.mirror_value_slots(scope._registry)
        return scope^

    # ===-------------------------------------------------------------------===#
    # ProviderContext implementation
    # ===-------------------------------------------------------------------===#

    def accepts_scoped(self) -> Bool:
        """Scoped providers cannot be resolved directly from the container."""
        return False

    def has_singleton_slot[T: Movable & Deinitable](self) -> Bool:
        return self._registry.slot_filled[T]()

    def singleton_copy[T: Movable & Deinitable](mut self) raises -> T:
        comptime if Self.traced:
            self._record_event("cache-hit", type_name[T](), "copy of the cached canonical instance")
        comptime if Self.collect_stats:
            self._stats.hits += 1
        return self._registry.slot_copy[T]()

    def cache_singleton[T: Movable & Deinitable](mut self, var instance: T) raises:
        comptime if Self.traced:
            self._record_event("cache-miss", type_name[T](), "cache slot empty — constructing")
            self._record_event("cache-insert", type_name[T](), "canonical instance stored")
        comptime if Self.debug_tracking:
            self._debug.record("cache-insert", type_name[T](), "canonical instance entered the cache")
        comptime if Self.collect_stats:
            self._stats.misses += 1
            self._stats.insertions += 1
        self._registry.fill_slot[T](instance^)

    def has_value_slot[T: Movable & Deinitable](self) -> Bool:
        return self._registry.slot_filled[T]()

    def value_copy[T: Movable & Deinitable](self) raises -> T:
        return self._registry.slot_copy[T]()

    def set_value_slot[T: Movable & Deinitable](mut self, var value: T) raises:
        self._registry.fill_slot[T](value^)

    def construct_service[T: Movable & Deinitable](mut self) raises -> T:
        comptime if conforms_to(T, Injectable):
            comptime if Self.traced:
                self._record_event("construct", type_name[T](), "Injectable.create wiring")
            comptime if Self.collect_stats:
                self._stats.constructions += 1
            var instance = T.create(self)
            comptime if conforms_to(T, InjectableLifecycle):
                comptime if Self.traced:
                    self._record_event("post-construct", type_name[T](), "lifecycle hook finished")
            return instance^
        else:
            comptime assert False, _not_injectable_message[T]()

    def note_factory_run[T: Movable & Deinitable](mut self) -> None:
        comptime if Self.traced:
            self._record_event("factory-run", type_name[T](), "factory provider executing")
        comptime if Self.collect_stats:
            self._stats.factory_runs += 1




# ===----------------------------------------------------------------------=== #
# Scope
# ===----------------------------------------------------------------------=== #


struct Scope[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](ProviderContext, Defaultable):
    """A logical resolution scope owning its own instance caches.

    Scoped providers are cached per scope; singleton and transient
    providers resolved through a scope are cached/created in the scope
    (see docs/usage.md and docs/scope-behavior-matrix.md for the exact
    lifetime semantics). The scope inherits the container's
    tracing/statistics/guard/debug-tracking configuration (`create_scope`
    propagates it).
    """

    var _registry: Self.registry
    var _trace: TraceLog[256]
    var _stats: CacheStats
    var _debug: DebugLog[64]
    var _closed: Bool
    var _guard_enabled: Bool
    var _resolution_active: List[Bool]
    var _resolution_path: Array[Int, 32]
    var _resolution_depth: Int
    var _multi_active: List[String]
    var _name: String

    def __init__(out self):
        validate_registry[Self.registry]()
        self._registry = Self.registry()
        self._trace = TraceLog[256]()
        self._stats = CacheStats()
        self._debug = DebugLog[64]()
        self._closed = False
        # The guard state is runtime-driven: `Self.reentrancy_guard` is
        # folded into a plain flag once (a Self-referencing comptime-if in
        # the resolution path can mis-evaluate in deeply nested
        # instantiation contexts on the target compiler; a runtime flag
        # never does), and the flag array is only built when the guard is
        # on — the unguarded specialization carries no extra state.
        self._guard_enabled = Self.reentrancy_guard
        self._resolution_active = List[Bool]()
        if self._guard_enabled:
            comptime active_count = chain_node_count[Self.registry]()
            # One allocation up front (reserve), then plain stores: the
            # flag array is the per-resolution guard's only state.
            self._resolution_active.reserve(active_count)
            for _ in range(active_count):
                self._resolution_active.append(False)
        self._resolution_path = Array[Int, 32](uninitialized=True)
        for i in range(32):
            self._resolution_path[i] = 0
        self._resolution_depth = 0
        self._multi_active = List[String]()
        self._name = String("")

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        """Resolves `T` in this scope's context.

        The `Movable & Deinitable` trait bounds route `LinearService`
        conformers away from the by-value path — a linear service is
        consumed through the container's visitor overload
        (`container.resolve[T](visitor)`), which constructs, lends, and
        destroys it explicitly.

        The scope carries its own re-entrancy tracking (a cycle through
        this scope's resolutions is detected exactly like the container's).
        """
        comptime if not chain_provides[Self.registry, T]():
            comptime assert False, _no_provider_message[T]()
        # Index-based cross-check: a service whose computed index is out
        # of the chain's bounds is not registered at all (the provides
        # query routes through the safe free-function dispatch, but
        # comptime condition evaluation can degrade in deeply nested
        # instantiation contexts on the target compiler — this check
        # turns any such miss into the same user-facing diagnostic).
        comptime idx = chain_service_index[Self.registry, T]()
        comptime active_size = chain_node_count[Self.registry]()
        comptime if idx >= active_size:
            comptime assert False, _no_provider_message[T]()
        if not self._guard_enabled:
            return chain_provide[T, Self, Self.registry](self)
        if self._resolution_active[idx]:
            raise Error(
                reentrancy_detected_message[T](
                    self._render_resolution_path()
                    + String(" -> ")
                    + type_name[T]()
                )
            )
        self._resolution_active[idx] = True
        if self._resolution_depth < 32:
            self._resolution_path[self._resolution_depth] = idx
            self._resolution_depth += 1
        try:
            var instance = chain_provide[T, Self, Self.registry](self)
            self._resolution_active[idx] = False
            if self._resolution_depth > 0:
                self._resolution_depth -= 1
            return instance^
        except e:
            self._resolution_active[idx] = False
            if self._resolution_depth > 0:
                self._resolution_depth -= 1
            raise e

    def _render_resolution_path(self) -> String:
        """Renders the active resolution path for the re-entrancy
        diagnostic (indices resolve to names through the registry chain)."""
        var out = String("")
        for i in range(self._resolution_depth):
            if out.byte_length() > 0:
                out += String(" -> ")
            out += self._registry.service_name_at(self._resolution_path[i])
        return out

    # ===-------------------------------------------------------------------===#
    # Optional dependencies and multi-bindings (P2-04 / P2-03)
    # ===-------------------------------------------------------------------===#

    def resolve_optional[T: Movable & Deinitable](mut self) raises -> Optional[T]:
        """Resolves `T` when the registry provides it; `None` otherwise
        (the scope's compile-time registry decides; see the container's
        `resolve_optional`)."""
        comptime if chain_provides[Self.registry, T]():
            return Optional[T](self.resolve[T]())
        return Optional[T](None)

    def resolve_all[T: Movable & Deinitable](mut self) raises -> List[T]:
        """Returns every implementation of `T` the registry declares, in
        registration order (see the container's `resolve_all`; the
        re-entrancy guard tracks the scope's own active collections)."""
        var out = List[T]()
        if self._guard_enabled:
            comptime name = type_name[T]()
            for active in self._multi_active:
                if active == name:
                    raise Error(
                        multi_reentrancy_message[T](
                            name + String(" -> <element> -> ") + name
                        )
                    )
            self._multi_active.append(name)
            try:
                chain_provide_all_into[Self.registry, T, Self](self, out)
                _ = self._multi_active.pop()
                return out^
            except e:
                _ = self._multi_active.pop()
                raise e
        chain_provide_all_into[Self.registry, T, Self](self, out)
        return out^

    def count_all[T: Movable & Deinitable](self) -> Int:
        """The number of implementations of `T` the registry declares
        (compile-time membership; see the container's `count_all`)."""
        return chain_count_base[Self.registry, T]()

    # ===-------------------------------------------------------------------===#
    # Assisted injection (P2-07)
    # ===-------------------------------------------------------------------===#

    def assisted[T: Movable & Deinitable, P: Movable & Deinitable](mut self, var param: P) raises -> T:
        """Constructs the assisted service `T` with runtime parameter
        `param` in this scope (the scope's resolver serves the service's
        `Inject` fields; see the container's `assisted`)."""
        comptime if not chain_provides[Self.registry, T]():
            comptime assert False, _no_provider_message[T]()
        comptime if chain_kind_of_disc[Self.registry, T]() != (
            provider_kind.assisted_provider._get_enum_discriminant()
        ):
            comptime assert False, _not_assisted_message[T]()
        comptime if Self.traced:
            self._record_event("construct", type_name[T](), "assisted construction (parameter supplied, in scope)")
        comptime if Self.collect_stats:
            self._stats.constructions += 1
        return chain_provide_assisted[Self.registry, T, P, Self](self, param^)

    def resolve_assisted[T: Movable & Deinitable, P: Movable & Deinitable](
        mut self, var param: P
    ) raises -> T:
        """The `DependencyResolver.resolve_assisted` capability in this
        scope: constructs the assisted service `T` with the runtime
        parameter `param` — the same compile-time-validated path as the
        scope's `assisted[T](param)`."""
        return self.assisted[T, P](param^)

    # ===-------------------------------------------------------------------===#
    # Named scopes and child scopes (P2-10)
    # ===-------------------------------------------------------------------===#

    def scope_name(self) -> String:
        """The scope's name (empty when unnamed). Names are diagnostics
        and tracing metadata: they appear in scope-create trace events
        and let operators correlate scope lifetimes with units of work."""
        return self._name

    def child_scope(mut self) raises -> Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]:
        """Opens a child scope of this scope with copy-inherited caches.

        The child inherits COPIES of what this scope has already resolved
        (its cached per-scope singletons and scoped canonical instances)
        plus mirrored value slots; new resolutions in the child construct
        child-local instances. Ownership is unambiguous: the child owns
        every copy outright — nothing is borrowed from the parent, so the
        child may outlive its parent and closing either owner releases
        exactly its own instances (parent closure never touches the
        child's copies, and vice versa). Lifetime leaks between parent and
        child are impossible by construction — there is no reference from
        one to the other.

        See docs/named-child-scopes.md for the full ownership lattice.
        """
        comptime if Self.traced:
            self._record_event("scope-create", "", "child scope opened with copy-inherited caches")
        comptime if Self.debug_tracking:
            self._debug.record("scope-create", "", "child scope opened with copy-inherited caches")
        comptime if Self.collect_stats:
            self._stats.scope_creations += 1
        var child = Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]()
        child._name = self._name
        self._registry.mirror_value_slots(child._registry)
        self._registry.mirror_cached_slots(child._registry)
        return child^

    def set_value[T: Movable & Deinitable](mut self, var value: T) raises:
        """Supplies the runtime value for the value provider of `T`."""
        comptime if not Self.registry.provides[T]():
            comptime assert False, _unregistered_value_message[T]()
        comptime if Self.registry.kind_of[T]()._get_enum_discriminant() != provider_kind.value_provider._get_enum_discriminant():
            comptime assert False, _not_value_provider_message[T]()
        comptime if Self.traced:
            self._record_event("value-set", type_name[T](), "value slot configured in scope")
        self._registry.fill_slot[T](value^)

    def has_value[T: Movable & Deinitable](self) -> Bool:
        """True when a value has been supplied for `T` (in this scope)."""
        return self._registry.slot_filled[T]()

    def value_inventory(self) -> String:
        """The scope's value-provider inventory (see the container's)."""
        var report = String("")
        _ = self._registry.describe_value_slots(report)
        if report.byte_length() == 0:
            return String("(no value providers registered)")
        return report

    def missing_values(self) -> String:
        """The scope's registered-but-unset value providers."""
        var report = String("")
        var missing = self._registry.describe_value_slots(report)
        if missing == 0:
            return String("")
        return String("missing runtime values (") + String(missing) + String("):\n") + report

    def validate_runtime(self) -> RuntimeValidation:
        """The scope's runtime validation (see the container's)."""
        var report = String("")
        var missing = self._registry.describe_value_slots(report)
        var problems = 0
        if missing > 0:
            problems += missing
            report = String("missing runtime values:\n") + report
        if self._resolution_depth > 0:
            problems += 1
            report += String("a resolution is in progress (called from inside a factory or post_construct?)\n")
        return RuntimeValidation(problems == 0, problems, report)

    def close_scope(mut self) -> None:
        """Releases every instance cached in this scope.

        Cached instances whose type conforms to `InjectableLifecycle`
        receive `pre_destruct` immediately before the release (while still
        fully usable); the slots are then cleared and the next resolution
        re-constructs. Value slots survive (configuration, not lifecycle
        state).

        Exactly-once semantics: each cached canonical instance receives at
        most one `pre_destruct` call per cached lifetime — the slot is
        emptied together with the release, so a repeated `close_scope()`
        finds only empty slots and releases nothing. `close_scope()` is
        therefore idempotent at the cache level and can never
        double-destroy.

        Observability: with tracing enabled, a `pre-destruct` event is
        recorded per released canonical instance (in release order) and a
        `scope-close` event afterwards; with statistics enabled, the
        release count is added to `releases`; with debug tracking enabled,
        the released names are recorded in the debug log (see
        `debug_report()`).
        """
        comptime if Self.traced or Self.collect_stats or Self.debug_tracking:
            var released_names = List[String]()
            var released = self._registry.collect_cached_services(released_names)
            comptime if Self.collect_stats:
                self._stats.releases += released
            comptime if Self.traced:
                for name in released_names:
                    self._record_event("pre-destruct", name, "cached canonical instance released")
                self._record_event_dynamic("scope-close", "", String(released) + String(" cached instances released"))
            comptime if Self.debug_tracking:
                for name in released_names:
                    self._debug.record("release", name, "cached canonical instance released by close_scope()")
                self._debug.record("scope-close", "", String(released) + String(" cached instances released"))
        self._registry.clear_slots()
        self._closed = True

    def was_closed(self) -> Bool:
        """True once `close_scope()` has run on this scope.

        The flag is informational (P0-04): resolution after close remains
        valid and re-constructs — mjdi's close is a non-terminal release,
        not a shutdown.
        """
        return self._closed

    def debug_report(self) -> String:
        """The scope's lifecycle-safety tracking report (empty when
        untracked)."""
        comptime if not Self.debug_tracking:
            return String("")
        return self._debug.format()

    def debug_count(self) -> Int:
        """The number of recorded debug-tracking entries (0 when untracked)."""
        comptime if not Self.debug_tracking:
            return 0
        return self._debug.count()

    def __deinit__(deinit self):
        """Destructor-time unclosed-resource diagnostic (P0-03).

        Only the `debug_tracking=True` specialization observes the drop;
        when the scope was never closed and cached instances still exist,
        one actionable diagnostic is printed (MJDI-D002).
        """
        comptime if Self.debug_tracking:
            if not self._closed:
                var names = List[String]()
                var cached = self._registry.collect_cached_services(names)
                if cached > 0:
                    var listing = String("")
                    for name in names:
                        listing += String("    - ") + name + String("\n")
                    print(
                        "mjdi debug [diagnostic MJDI-D002]: Scope dropped without close_scope() "
                        "while " + String(cached) + " cached instance(s) exist:"
                    )
                    print(listing, end="")
                    print(
                        "    The cached instances were released by Mojo's ordinary deinitialization;"
                    )
                    print(
                        "    their pre_destruct hooks did NOT run. Call close_scope() (or use the "
                        "with_scope guard) when your services declare lifecycle hooks."
                    )

    def trace_report(self) -> String:
        """The scope's formatted lifecycle trace."""
        return self._trace.format()

    def trace_count(self) -> Int:
        """The number of events recorded in this scope."""
        return self._trace.count()

    def trace_event(self, index: Int) -> String:
        """The formatted event at `index`."""
        return self._trace.event(index)

    def trace_overflowed(self) -> Bool:
        """True when the scope's trace log was truncated."""
        return self._trace.overflowed()

    def stats_snapshot(self) -> CacheStats:
        """A copy of this scope's cache-statistics counters."""
        return self._stats.copy()

    def stats_report(self) -> String:
        """This scope's cache-statistics counters as one line."""
        return self._stats.format()

    def reset_stats(mut self) -> None:
        """Clears this scope's cache-statistics counters."""
        self._stats = CacheStats()

    @inline(.always)
    def _record_event(mut self, kind: StaticString, service: String, detail: StaticString) -> None:
        comptime if Self.traced:
            self._trace.record(String(kind), service, String(detail))

    @inline(.always)
    def _record_event_dynamic(mut self, kind: StaticString, service: String, detail: String) -> None:
        """Records one lifecycle event with a runtime-built detail string."""
        comptime if Self.traced:
            self._trace.record(String(kind), service, detail)

    def accepts_scoped(self) -> Bool:
        """Scoped providers resolve inside a scope."""
        return True

    def has_singleton_slot[T: Movable & Deinitable](self) -> Bool:
        return self._registry.slot_filled[T]()

    def singleton_copy[T: Movable & Deinitable](mut self) raises -> T:
        comptime if Self.traced:
            self._record_event("cache-hit", type_name[T](), "copy of the cached canonical instance")
        comptime if Self.collect_stats:
            self._stats.hits += 1
        return self._registry.slot_copy[T]()

    def cache_singleton[T: Movable & Deinitable](mut self, var instance: T) raises:
        comptime if Self.traced:
            self._record_event("cache-miss", type_name[T](), "cache slot empty — constructing")
            self._record_event("cache-insert", type_name[T](), "canonical instance stored")
        comptime if Self.debug_tracking:
            self._debug.record("cache-insert", type_name[T](), "canonical instance entered the cache")
        comptime if Self.collect_stats:
            self._stats.misses += 1
            self._stats.insertions += 1
        self._registry.fill_slot[T](instance^)

    def has_value_slot[T: Movable & Deinitable](self) -> Bool:
        return self._registry.slot_filled[T]()

    def value_copy[T: Movable & Deinitable](self) raises -> T:
        return self._registry.slot_copy[T]()

    def set_value_slot[T: Movable & Deinitable](mut self, var value: T) raises:
        self._registry.fill_slot[T](value^)

    def construct_service[T: Movable & Deinitable](mut self) raises -> T:
        comptime if conforms_to(T, Injectable):
            comptime if Self.traced:
                self._record_event("construct", type_name[T](), "Injectable.create wiring (in scope)")
            comptime if Self.collect_stats:
                self._stats.constructions += 1
            var instance = T.create(self)
            comptime if conforms_to(T, InjectableLifecycle):
                comptime if Self.traced:
                    self._record_event("post-construct", type_name[T](), "lifecycle hook finished")
            return instance^
        else:
            comptime assert False, _not_injectable_message[T]()

    def note_factory_run[T: Movable & Deinitable](mut self) -> None:
        comptime if Self.traced:
            self._record_event("factory-run", type_name[T](), "factory provider executing (in scope)")
        comptime if Self.collect_stats:
            self._stats.factory_runs += 1




# ===----------------------------------------------------------------------=== #
# Message builders (runtime-shaped comptime strings)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def _no_provider_message[T: AnyType]() -> String:
    comptime head = "mjdi: no provider is registered for '"
    comptime tail = (
        "'. Register it with Registry().register[...](or a value/factory/"
        "alias provider) before resolving it. [diagnostic MJDI-E011]"
    )
    return String(comptime (head + type_name[T]() + tail))


@inline(.always)
def _unregistered_value_message[T: AnyType]() -> String:
    comptime head = "mjdi: cannot set a runtime value for '"
    comptime mid = "' because it is not registered as a value provider (use "
    comptime tail = "Registry().register_value[...]()). [diagnostic MJDI-E012]"
    return String(comptime (head + type_name[T]() + mid + type_name[T]() + tail))


@inline(.always)
def _not_value_provider_message[T: AnyType]() -> String:
    comptime head = "mjdi: '"
    comptime tail = (
        "' is not registered as a value provider, so set_value does not apply."
        " [diagnostic MJDI-E013]"
    )
    return String(comptime (head + type_name[T]() + tail))


@inline(.always)
def _not_injectable_message[T: AnyType]() -> String:
    comptime head = "mjdi: class provider '"
    comptime tail = (
        "' does not conform to the Injectable trait. Conform the struct to "
        "Injectable (or register it as a value or factory provider instead)."
        " [diagnostic MJDI-E014]"
    )
    return String(comptime (head + type_name[T]() + tail))


@inline(.always)
def _not_assisted_message[T: AnyType]() -> String:
    comptime head = "mjdi: '"
    comptime tail = (
        "' is registered as a non-assisted provider and cannot be "
        "constructed with assisted[T](param) — its construction takes no "
        "runtime parameter. Use resolve[T](), or re-register the service "
        "with register_assisted[T, P](). [diagnostic MJDI-E030]"
    )
    return String(comptime (head + type_name[T]() + tail))
