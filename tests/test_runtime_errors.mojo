# P0-08: runtime error consistency — the four runtime error categories all
# carry stable diagnostic IDs, service/type context, and actionable
# remediation (see docs/runtime-error-reference.md).
#
# Contract under test:
# 1. Unset value provider  -> raisable Error carrying MJDI-R002, the type,
#    the set_value remediation, and the validate_runtime suggestion.
# 2. Out-of-scope access   -> raisable Error carrying MJDI-R001, the type,
#    and the create_scope/with_scope remediation (also for scoped-target
#    aliases).
# 3. Factory failure       -> raisable Error carrying MJDI-R004, the type,
#    the operation, and the ORIGINAL factory cause preserved verbatim.
# 4. Unresolved Inject     -> abort diagnostic carrying MJDI-A001 (verified
#    through the crash-expected runner entry; this file pins the raisable
#    categories).
# 5. Custom-resolver defaults -> a DependencyResolver that opts out of the
#    P2 capabilities raises MJDI-R005 (optional), MJDI-R006 (multi-binding)
#    and MJDI-R008 (assisted), each naming the type and the deliberate
#    opt-in contract.
# Compile-time diagnostics remain distinct: they fail compilation with the
# MJDI-E* identifiers (pinned in the compile-fail fixtures).
from std.testing import assert_equal

from mjdi import Container, DependencyResolver, Injectable, Inject, Registry
from mjdi.testing import assert_resolve_fails_with
from mjdi.provider import provider_scope


struct Config(Copyable):
    var label: String

    def __init__(out self, var label: String):
        self.label = label^

    def __init__(out self, *, copy: Self):
        self.label = copy.label


struct Consumer(Injectable):
    var config: Inject[Config]

    def __init__(out self):
        self.config = Inject[Config]()


struct ScopedSession(Injectable, Copyable):
    def __init__(out self):
        pass

    def __init__(out self, *, copy: Self):
        pass


struct Client(Copyable):
    var connected: Bool

    def __init__(out self, var connected: Bool):
        self.connected = connected^

    def __init__(out self, *, copy: Self):
        self.connected = copy.connected


def broken_factory() raises -> Client:
    raise Error("connection refused")


def require_fragment(message: String, fragment: String) raises:
    """Asserts `message` contains `fragment`, embedding the message in the
    failure output."""
    if message.find(fragment) == -1:
        raise Error("the diagnostic must contain '" + fragment + "':\n" + message)


# --- a custom resolver that opts out of every P2 capability ---
# `resolve` is the only required method; the optional (R005),
# multi-binding (R006) and assisted (R008) capabilities raise from their
# trait defaults, mirroring the documented deliberate opt-in contract.
struct MinimalResolver(DependencyResolver):
    def __init__(out self):
        pass

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        raise Error("not implemented")


def probe_optional[R: DependencyResolver](mut r: R) raises:
    var caught = False
    var msg = String("")
    try:
        _ = r.resolve_optional[Config]()
    except e:
        caught = True
        msg = String(e)
    assert_equal(caught, True, "resolve_optional default raises")
    require_fragment(msg, "MJDI-R005")
    require_fragment(msg, "Config")
    require_fragment(msg, "resolve_optional")


def probe_all[R: DependencyResolver](mut r: R) raises:
    var caught = False
    var msg = String("")
    try:
        _ = r.resolve_all[Config]()
    except e:
        caught = True
        msg = String(e)
    assert_equal(caught, True, "resolve_all default raises")
    require_fragment(msg, "MJDI-R006")
    require_fragment(msg, "Config")
    require_fragment(msg, "resolve_all")


def probe_assisted[R: DependencyResolver](mut r: R) raises:
    var caught = False
    var msg = String("")
    try:
        _ = r.resolve_assisted[Client, String]("param")
    except e:
        caught = True
        msg = String(e)
    assert_equal(caught, True, "resolve_assisted default raises")
    require_fragment(msg, "MJDI-R008")
    require_fragment(msg, "Client")
    require_fragment(msg, "resolve_assisted")


def main() raises:
    # --- 1: unset value provider (MJDI-R002) ---
    comptime vreg = (
        Registry()
        .register_value[Config]()
        .register[Consumer]()
    )
    var vapp = Container[type_of(vreg)]()
    var failed = False
    var message = String("")
    try:
        _ = vapp.resolve[Consumer]()
    except e:
        failed = True
        message = String(e)
    assert_equal(failed, True, "resolving an unset value provider raises")
    require_fragment(message, "MJDI-R002")
    require_fragment(message, "Config")
    require_fragment(message, "set_value")
    require_fragment(message, "validate_runtime")
    # The same error surfaces through the test helper.
    assert_resolve_fails_with[Consumer](vapp, "MJDI-R002")

    # --- 2: out-of-scope access (MJDI-R001) ---
    comptime sreg = Registry().register[ScopedSession, provider_scope.scoped]()
    var sapp = Container[type_of(sreg)]()
    failed = False
    try:
        _ = sapp.resolve[ScopedSession]()
    except e:
        failed = True
        message = String(e)
    assert_equal(failed, True, "resolving a scoped provider from the container raises")
    require_fragment(message, "MJDI-R001")
    require_fragment(message, "ScopedSession")
    require_fragment(message, "create_scope")
    require_fragment(message, "with_scope")

    # --- 3: factory failure with preserved cause (MJDI-R004) ---
    comptime freg = Registry().register_factory[Client, broken_factory]()
    var fapp = Container[type_of(freg)]()
    failed = False
    try:
        _ = fapp.resolve[Client]()
    except e:
        failed = True
        message = String(e)
    assert_equal(failed, True, "a factory failure raises")
    require_fragment(message, "MJDI-R004")
    require_fragment(message, "Client")
    require_fragment(message, "the factory function")
    require_fragment(message, "Underlying cause: connection refused")
    # The cause is preserved through every repeated attempt (factory runs
    # once per resolution; the wrapper never swallows or replaces it).
    assert_resolve_fails_with[Client](fapp, "connection refused")
    assert_resolve_fails_with[Client](fapp, "MJDI-R004")

    # --- 4: cached-factory scopes carry the same contract ---
    comptime cfreg = Registry().register_factory[Client, broken_factory, provider_scope.singleton]()
    var cfapp = Container[type_of(cfreg)]()
    assert_resolve_fails_with[Client](cfapp, "MJDI-R004")
    assert_resolve_fails_with[Client](cfapp, "constructing the singleton canonical instance")

    # The error is raisable and catchable: the failure mode is unchanged.
    var caught = False
    try:
        _ = fapp.resolve[Client]()
    except e:
        caught = True
    assert_equal(caught, True, "factory failures stay raisable Errors")

    # --- 5: custom-resolver capability defaults (MJDI-R005/R006/R008) ---
    var res = MinimalResolver()
    probe_optional[MinimalResolver](res)
    probe_all[MinimalResolver](res)
    probe_assisted[MinimalResolver](res)

    print("PASS test_runtime_errors")
