# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Observability data types: lifecycle tracing, cache statistics, and runtime
# validation results.
#
# These are plain value types shared by `Container` and `Scope`. They are
# deliberately dependency-free (only `String` and `List` from the standard
# library) so every mjdi module can use them without introducing cycles:
#
# - `TraceEvent` / `TraceLog` — an optional, bounded, ordered event log
#   (P1-15 lifecycle tracing). Containers record events only in the
#   `traced=True` specialization, so tracing is disabled by default and
#   costs nothing at runtime when disabled.
# - `CacheStats` — optional cache statistics counters (P1-16). Counters are
#   mutated only in the `collect_stats=True` specialization; reading them
#   always works.
# - `RuntimeValidation` — the structured result of `validate_runtime()`
#   (P1-07 strict startup validation): a validity flag, a problem count,
#   and a human-readable report.
# - `DebugLog` — the opt-in lifecycle-safety tracking log (P0-03). Recorded
#   only in the `debug_tracking=True` specialization of `Container`/`Scope`;
#   read through `debug_report()`. When a tracked container or scope is
#   dropped without its explicit release call while cached instances still
#   exist, the destructor prints one actionable diagnostic (MJDI-D001 /
#   MJDI-D002) — the destructor is the only point where "never closed" is
#   safely observable, and it can only print (it cannot raise).
#
# None of these types introduce a logging dependency: they are filled by
# mjdi itself and read by application or test code (pull model). A
# push-model callback/observer interface is not provided because the
# supported Mojo compiler cannot store capturing closures or function
# values with comptime-parameterized containers safely; see
# `docs/lifecycle-tracing.md` for the documented limitation.
#

from std.collections import List


# ===----------------------------------------------------------------------=== #
# Lifecycle tracing
# ===----------------------------------------------------------------------=== #


struct TraceEvent(Defaultable, Copyable, Movable, Deinitable):
    """One recorded lifecycle event (P1-15).

    `kind`, `service`, and `detail` are plain strings; see
    `docs/lifecycle-tracing.md` for the full event vocabulary. Events are
    recorded in the order the operations happened, so the log is
    deterministic for a deterministic program.
    """

    var kind: String
    var service: String
    var detail: String

    def __init__(out self):
        self.kind = String("")
        self.service = String("")
        self.detail = String("")

    def __init__(out self, var kind: String, var service: String, var detail: String):
        self.kind = kind^
        self.service = service^
        self.detail = detail^

    def __init__(out self, *, copy: Self):
        self.kind = copy.kind
        self.service = copy.service
        self.detail = copy.detail

    def format(self) -> String:
        """Renders the event as `<kind>: <service> (<detail>)`."""
        return self.kind + String(": ") + self.service + String(" (") + self.detail + String(")")


struct TraceLog[capacity: Int = 256](Defaultable, Movable, Deinitable):
    """A bounded, ordered trace-event log (P1-15).

    The log keeps at most `capacity` events; once full it stops recording
    and sets the overflow flag (inspecting `overflowed()` tells you the
    log is truncated). The default capacity of 256 covers the event count
    of typical test scenarios; raise it through the `TraceLog[N]`
    parameter when tracing longer programs.
    """

    var _events: List[TraceEvent]
    var _overflowed: Bool

    def __init__(out self):
        self._events = List[TraceEvent]()
        self._overflowed = False

    def record(mut self, kind: String, service: String, detail: String):
        """Appends one event unless the log is full."""
        if len(self._events) >= Self.capacity:
            self._overflowed = True
            return
        self._events.append(TraceEvent(kind, service, detail))

    def record(mut self, kind: StaticString, service: StaticString, detail: StaticString):
        """Appends one event from string literals."""
        if len(self._events) >= Self.capacity:
            self._overflowed = True
            return
        self._events.append(
            TraceEvent(String(kind), String(service), String(detail))
        )

    def count(self) -> Int:
        """The number of recorded events."""
        return len(self._events)

    def overflowed(self) -> Bool:
        """True when events were dropped because the log was full."""
        return self._overflowed

    def event(self, index: Int) -> String:
        """The formatted event at `index` (asserts on out-of-range access)."""
        return self._events[index].format()

    def format(self) -> String:
        """Renders every event, one per line, in order."""
        var out = String("")
        for event in self._events:
            out += event.format()
            out += String("\n")
        comptime if Self.capacity == 0:
            return String("")
        if self._overflowed:
            out += String("... trace truncated at ")
            out += String(Self.capacity)
            out += String(" events\n")
        return out

    def reset(mut self):
        """Clears the log (the overflow flag resets too)."""
        self._events = List[TraceEvent]()
        self._overflowed = False


# ===----------------------------------------------------------------------=== #
# Cache statistics
# ===----------------------------------------------------------------------=== #


struct CacheStats(Defaultable, Copyable, Movable, Deinitable):
    """Counters describing a container's or scope's cache activity (P1-16).

    - `hits` — cache lookups served from a filled singleton/scoped slot
      (every copy handed out of a cached canonical instance).
    - `misses` — cache lookups that found the slot empty (each leads to a
      construction and an insertion).
    - `constructions` — service constructions through the Injectable
      contract.
    - `insertions` — canonical instances stored into cache slots.
    - `releases` — canonical instances released by `close()` /
      `close_scope()`.
    - `factory_runs` — factory provider executions.
    - `scope_creations` — scopes created by this container.

    Counters are per-owner (container or scope); scopes do not count scope
    creations. Thread-safety: containers are single-threaded (see
    `docs/concurrency.md`), so the counters need no synchronization.
    """

    var hits: Int
    var misses: Int
    var constructions: Int
    var insertions: Int
    var releases: Int
    var factory_runs: Int
    var scope_creations: Int

    def __init__(out self):
        self.hits = 0
        self.misses = 0
        self.constructions = 0
        self.insertions = 0
        self.releases = 0
        self.factory_runs = 0
        self.scope_creations = 0

    def __init__(out self, *, copy: Self):
        self.hits = copy.hits
        self.misses = copy.misses
        self.constructions = copy.constructions
        self.insertions = copy.insertions
        self.releases = copy.releases
        self.factory_runs = copy.factory_runs
        self.scope_creations = copy.scope_creations

    def format(self) -> String:
        """Renders the counters as a single deterministic line."""
        var out = String("hits=") + String(self.hits)
        out += String(" misses=") + String(self.misses)
        out += String(" constructions=") + String(self.constructions)
        out += String(" insertions=") + String(self.insertions)
        out += String(" releases=") + String(self.releases)
        out += String(" factory_runs=") + String(self.factory_runs)
        out += String(" scope_creations=") + String(self.scope_creations)
        return out


# ===----------------------------------------------------------------------=== #
# Runtime validation
# ===----------------------------------------------------------------------=== #


struct RuntimeValidation(Defaultable, Copyable, Movable, Deinitable):
    """The structured result of `Container.validate_runtime()` (P1-07).

    `valid` is `True` exactly when `problem_count` is zero. `report` is
    the human-readable problem list (empty when valid). Runtime validation
    is deliberately narrow: it inspects value slots and container
    preconditions only — it never resolves services, never runs factories,
    and never constructs dependencies. Compile-time graph validation
    remains the primary validation mechanism (see
    `docs/compile-time-validation.md`).
    """

    var valid: Bool
    var problem_count: Int
    var report: String

    def __init__(out self):
        self.valid = True
        self.problem_count = 0
        self.report = String("")

    def __init__(out self, *, copy: Self):
        self.valid = copy.valid
        self.problem_count = copy.problem_count
        self.report = copy.report

    def __init__(out self, var valid: Bool, var problem_count: Int, var report: String):
        self.valid = valid
        self.problem_count = problem_count
        self.report = report^

    def format(self) -> String:
        """Renders the verdict plus the report."""
        if self.valid:
            return String("valid: yes (0 problems)")
        return (
            String("valid: no (")
            + String(self.problem_count)
            + String(" problems)\n")
            + self.report
        )


# ===----------------------------------------------------------------------=== #
# Lifecycle-safety debug tracking (P0-03)
# ===----------------------------------------------------------------------=== #


struct DebugLog[capacity: Int = 64](Defaultable, Movable, Deinitable):
    """The opt-in lifecycle-safety tracking log (P0-03).

    Recorded only by the `debug_tracking=True` specialization of
    `Container`/`Scope`; the default specializations never construct or
    touch it, so default behavior is unchanged and the tracking costs
    nothing when disabled. Entries follow the `TraceEvent` vocabulary:

    - `cache-insert: <service>` — a canonical instance entered a cache slot
      (singleton, scoped, or alias cache in this container/scope);
    - `release: <service>` — the canonical instance was released by an
      explicit `close()` / `close_scope()`;
    - `container-close` / `scope-close` — the release call completed.

    Value slots are deliberately NOT tracked: they hold application
    configuration (not lifecycle state), survive close by design, and are
    released by ordinary deinitialization like any other value. Linear
    services are not tracked either: they are never cached — the visitor
    overload of `resolve` destroys them explicitly on every path.

    The destructor-time unclosed-resource diagnostics (MJDI-D001/D002) are
    printed by `Container`/`Scope.__deinit__` in the tracked specialization;
    they cannot be recorded here, because the log dies with its owner.
    """

    var _events: List[TraceEvent]
    var _overflowed: Bool

    def __init__(out self):
        self._events = List[TraceEvent]()
        self._overflowed = False

    def record(mut self, kind: StaticString, service: String, detail: StaticString):
        """Appends one entry unless the log is full."""
        if len(self._events) >= Self.capacity:
            self._overflowed = True
            return
        self._events.append(TraceEvent(String(kind), service, String(detail)))

    def record(mut self, kind: StaticString, service: String, detail: String):
        """Appends one entry with a runtime-built detail string."""
        if len(self._events) >= Self.capacity:
            self._overflowed = True
            return
        self._events.append(TraceEvent(String(kind), service, detail))

    def count(self) -> Int:
        """The number of recorded entries."""
        return len(self._events)

    def overflowed(self) -> Bool:
        """True when entries were dropped because the log was full."""
        return self._overflowed

    def event(self, index: Int) -> String:
        """The formatted entry at `index` (asserts on out-of-range)."""
        return self._events[index].format()

    def format(self) -> String:
        """Renders every entry, one per line, in order."""
        var out = String("")
        for event in self._events:
            out += event.format()
            out += String("\n")
        comptime if Self.capacity == 0:
            return String("")
        if self._overflowed:
            out += String("... debug log truncated at ")
            out += String(Self.capacity)
            out += String(" entries\n")
        return out

    def reset(mut self):
        """Clears the log (the overflow flag resets too)."""
        self._events = List[TraceEvent]()
        self._overflowed = False
