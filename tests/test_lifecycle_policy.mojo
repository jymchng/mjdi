# P0-05: the lifecycle failure policy — what happens when cleanup fails,
# pinned by tests (see docs/lifecycle-failure-policy.md).
#
# The policy:
# 1. `pre_destruct` is non-raising by contract (its trait signature has no
#    `raises`). Cleanup code that can fail must handle its own failures
#    inside the hook (record status, log) — mjdi cannot observe a failure
#    the hook does not raise.
# 2. Every cached canonical instance receives AT MOST ONE `pre_destruct`
#    call per cached lifetime: never zero while mjdi owns the release, and
#    never twice (no repeated cleanup attempts on the same instance).
# 3. A release walk never stops halfway: `close()`/`close_scope()` clear
#    every slot in one pass (a non-raising hook cannot abort the walk), so
#    every cached instance is released even when a sibling's hook behaved
#    badly.
# 4. `post_construct` MAY raise: the error propagates out of `resolve`,
#    the half-built instance is discarded, nothing is cached, and
#    `pre_destruct` is NOT called for it (mjdi only releases what it
#    cached). The next resolution constructs fresh.
from std.testing import assert_equal

from mjdi import Container, Injectable, InjectableLifecycle, Inject, Registry
from mjdi.testing import assert_resolve_fails_with
from mjdi.provider import provider_scope


struct Config(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


# --- a service whose cleanup "fails" and handles the failure itself ---
# --- (the sanctioned pattern under the non-raising contract)      ---
struct FlakyCleanup(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]
    var cleanup_attempts: Int
    var cleanup_status: String

    def __init__(out self):
        self.config = Inject[Config]()
        self.cleanup_attempts = 0
        self.cleanup_status = "never-run"

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()
        self.cleanup_attempts = copy.cleanup_attempts
        self.cleanup_status = copy.cleanup_status

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        # Simulated fallible work: the hook handles its own failure and
        # records the outcome. It MUST NOT raise (the release paths cannot
        # propagate errors) and it must not be invoked twice.
        self.cleanup_attempts += 1
        if self.cleanup_attempts == 1:
            self.cleanup_status = "failed-and-handled"
        else:
            self.cleanup_status = "error: cleanup ran twice"

    def status(self) -> String:
        return self.cleanup_status


# --- a healthy sibling released in the same walk ---
struct Healthy(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        pass


# --- a service whose post_construct fails: construction-time failure ---
struct BadWiring(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def post_construct(mut self) raises:
        raise Error("post-construct boom")

    def pre_destruct(mut self):
        # MUST never run: the instance was never cached.
        print("pre-destruct: bad-wiring (WRONG — must not happen)")


def main() raises:
    # --- 1+2+3: one cleanup attempt per instance; the walk releases every
    # --- sibling even though one hook "failed" (and handled it) ---
    comptime reg = (
        Registry()
        .register_value[Config]()
        .register[FlakyCleanup, provider_scope.singleton]()
        .register[Healthy, provider_scope.singleton]()
    )
    var app = Container[type_of(reg), True]()
    app.set_value[Config](Config("cfg"))
    _ = app.resolve[FlakyCleanup]()
    _ = app.resolve[Healthy]()

    app.close()
    # Exactly one pre_destruct per cached instance (trace events, newest
    # first: Healthy, then FlakyCleanup).
    var flaky_released = 0
    var healthy_released = 0
    for i in range(app.trace_count()):
        var event = app.trace_event(i)
        if event.find("pre-destruct: FlakyCleanup") != -1:
            flaky_released += 1
        if event.find("pre-destruct: Healthy") != -1:
            healthy_released += 1
    assert_equal(flaky_released, 1, "exactly one cleanup attempt for the flaky service")
    assert_equal(healthy_released, 1, "the healthy sibling was released in the same walk")

    # A repeated close does not re-run any cleanup (no double attempts).
    app.close()
    var flaky_released_again = 0
    for i in range(app.trace_count()):
        if app.trace_event(i).find("pre-destruct: FlakyCleanup") != -1:
            flaky_released_again += 1
    assert_equal(flaky_released_again, 1, "no second cleanup attempt on repeated close")

    # Scope spelling of the same contract.
    comptime sreg = (
        Registry()
        .register_value[Config]()
        .register[FlakyCleanup, provider_scope.scoped]()
        .register[Healthy, provider_scope.scoped]()
    )
    var sapp = Container[type_of(sreg), True]()
    sapp.set_value[Config](Config("cfg"))
    var scope = sapp.create_scope()
    _ = scope.resolve[FlakyCleanup]()
    _ = scope.resolve[Healthy]()
    scope.close_scope()
    scope.close_scope()
    var scope_flaky_releases = 0
    for i in range(scope.trace_count()):
        if scope.trace_event(i).find("pre-destruct: FlakyCleanup") != -1:
            scope_flaky_releases += 1
    assert_equal(scope_flaky_releases, 1, "scope close: exactly one cleanup attempt per instance")

    # --- 4: post_construct failure propagates; nothing is cached; no
    # --- pre_destruct for the discarded instance ---
    comptime breg = (
        Registry()
        .register_value[Config]()
        .register[BadWiring, provider_scope.singleton]()
    )
    var bapp = Container[type_of(breg), True]()
    bapp.set_value[Config](Config("cfg"))
    assert_resolve_fails_with[BadWiring](bapp, "post-construct boom")
    assert_equal(bapp.stats_report().find("insertions=0") != -1, True,
        "a failed construction caches nothing")
    var bad_releases = 0
    for i in range(bapp.trace_count()):
        if bapp.trace_event(i).find("pre-destruct") != -1:
            bad_releases += 1
    assert_equal(bad_releases, 0, "pre_destruct never runs for a discarded half-built instance")

    # The failed resolution left no state behind: the next resolution
    # attempts a fresh construction (and fails the same way — the service
    # is deterministic here, but the container side is clean).
    assert_resolve_fails_with[BadWiring](bapp, "post-construct boom")

    print("PASS test_lifecycle_policy")
