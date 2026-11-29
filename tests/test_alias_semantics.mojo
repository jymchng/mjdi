# P0-09: alias semantics hardening — the complete alias contract, pinned by
# tests (see docs/alias-semantics.md).
#
# Contract under test:
# 1. An alias binds LIFETIMES, not instances: resolving `From` constructs
#    `From` through its own Injectable contract — the target's canonical
#    instance is never constructed or shared (composition is the way to
#    share implementations).
# 2. Cache ownership: the alias owns a separate cache slot for `From` in
#    the resolving context. A singleton-target alias caches `From` exactly
#    once per context; the target slot stays empty.
# 3. Lifetime inheritance: the alias's effective lifetime is the target's
#    (transient/singleton/scoped, tested for each).
# 4. Cleanup: close()/close_scope() releases the alias's own cached
#    instance exactly once, with pre_destruct for lifecycle services; the
#    target's cache is released separately (only if the target was
#    resolved itself).
# 5. Precedence: aliasing an already-registered type overrides the previous
#    registration for that type (last registration wins; head-first
#    dispatch).
# 6. Alias chains are NOT supported: the target must be a class provider,
#    so alias-to-alias fails compilation (MJDI-E017 — pinned by
#    tests/compile_fail/cf_alias_target_alias.mojo) and cycles are
#    impossible (MJDI-E019).
from std.testing import assert_equal

from mjdi import Container, Injectable, InjectableLifecycle, Inject, Registry
from mjdi.provider import provider_scope


struct Config(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


struct Target(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        pass


struct Front(Injectable, Copyable, InjectableLifecycle):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        pass


# The transient spellings need no Copyable; kept distinct per section.
struct TransientFront(Injectable):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()


def main() raises:
    # --- 1+2: the alias constructs its own instance; the target slot
    # --- stays empty; the alias caches exactly once ---
    comptime reg = (
        Registry()
        .register_value[Config]()
        .register[Target, provider_scope.singleton]()
        .register_alias[Front, Target]()
    )
    var app = Container[type_of(reg), False, True, True, True]()
    app.set_value[Config](Config("a"))
    var f1 = app.resolve[Front]()
    var f2 = app.resolve[Front]()
    assert_equal(f2.config.value().label, "a", "the alias source resolves through its own Injectable contract")
    assert_equal(app.stats_report().find("constructions=1") != -1, True,
        "the singleton-target alias cached Front exactly once:\n" + app.stats_report())
    # The TARGET was never resolved, so its slot is still empty: the debug
    # log records exactly one cache-insert (Front), none for Target.
    if app.debug_report().find("cache-insert: Target") != -1:
        raise Error("resolving the alias must not construct or cache the target:\n" + app.debug_report())
    assert_equal(app.debug_count() >= 1, True, "the alias insertion is tracked")

    # --- 3: lifetime inheritance for each target lifetime ---
    # transient target -> fresh alias source per resolution
    comptime treg = (
        Registry()
        .register_value[Config]()
        .register[Target]()
        .register_alias[TransientFront, Target]()
    )
    var tapp = Container[type_of(treg), False, True]()
    tapp.set_value[Config](Config("t"))
    _ = tapp.resolve[TransientFront]()
    _ = tapp.resolve[TransientFront]()
    assert_equal(tapp.stats_report().find("constructions=2") != -1, True,
        "a transient-target alias constructs fresh per resolution")
    assert_equal(tapp.stats_report().find("insertions=0") != -1, True,
        "a transient-target alias caches nothing")

    # scoped target -> the alias source caches per scope (and only in a scope)
    comptime screg = (
        Registry()
        .register_value[Config]()
        .register[Target, provider_scope.scoped]()
        .register_alias[Front, Target]()
    )
    var scapp = Container[type_of(screg), False, True]()
    scapp.set_value[Config](Config("s"))
    # Pins MJDI-R001: a scoped-target alias resolved from the container is
    # rejected with the same diagnostic as any scoped provider.
    var scoped_failed = False
    var scoped_message = String("")
    try:
        _ = scapp.resolve[Front]()
    except e:
        scoped_failed = True
        scoped_message = String(e)
    if not scoped_failed:
        raise Error("a scoped-target alias must be rejected from the container")
    if scoped_message.find("MJDI-R001") == -1:
        raise Error("the scoped-from-container diagnostic must carry MJDI-R001:\n" + scoped_message)
    var scope_a = scapp.create_scope()
    var scope_b = scapp.create_scope()
    _ = scope_a.resolve[Front]()
    _ = scope_a.resolve[Front]()
    _ = scope_b.resolve[Front]()
    assert_equal(scope_a.stats_report().find("constructions=1") != -1, True,
        "the scoped-target alias caches Front once per scope")
    assert_equal(scope_b.stats_report().find("constructions=1") != -1, True,
        "each scope owns its own alias cache entry")

    # --- 4: cleanup — the alias cache is released exactly once ---
    comptime crel = (
        Registry()
        .register_value[Config]()
        .register[Target, provider_scope.singleton]()
        .register_alias[Front, Target]()
    )
    var capp = Container[type_of(crel), True]()
    capp.set_value[Config](Config("c"))
    _ = capp.resolve[Front]()
    capp.close()
    var front_releases = 0
    var target_releases = 0
    for i in range(capp.trace_count()):
        var event = capp.trace_event(i)
        if event.find("pre-destruct: Front") != -1:
            front_releases += 1
        if event.find("pre-destruct: Target") != -1:
            target_releases += 1
    assert_equal(front_releases, 1, "close released the cached alias instance exactly once")
    assert_equal(target_releases, 0, "close released nothing for the unresolved target")

    # Resolving the target itself, then closing, releases both independently.
    var capp2 = Container[type_of(crel), True]()
    capp2.set_value[Config](Config("c"))
    _ = capp2.resolve[Front]()
    _ = capp2.resolve[Target]()
    capp2.close()
    var front_releases2 = 0
    var target_releases2 = 0
    for i in range(capp2.trace_count()):
        var event = capp2.trace_event(i)
        if event.find("pre-destruct: Front") != -1:
            front_releases2 += 1
        if event.find("pre-destruct: Target") != -1:
            target_releases2 += 1
    assert_equal(front_releases2, 1, "each cache slot is released exactly once (alias)")
    assert_equal(target_releases2, 1, "each cache slot is released exactly once (target)")

    # --- 5: precedence — the alias overrides an existing registration ---
    comptime oreg = (
        Registry()
        .register_value[Config]()
        .register[Target]()
        .register[Front]()
        .register_alias[Front, Target]()
    )
    var oapp = Container[type_of(oreg), False, True]()
    oapp.set_value[Config](Config("o"))
    _ = oapp.resolve[Front]()
    assert_equal(oapp.stats_report().find("constructions=1") != -1, True,
        "the alias (registered last) wins the dispatch for Front")
    _ = oapp.resolve[Target]()
    assert_equal(oapp.stats_report().find("constructions=2") != -1, True,
        "the target provider remains independently resolvable")

    print("PASS test_alias_semantics")

