# ===----------------------------------------------------------------------=== #
# Example 05: singleton lifetime across consumers.
# ===----------------------------------------------------------------------=== #
# Singleton lifetime: one canonical construction per container.
#
# `AuditLog` is registered with `provider_scope.singleton`: the first
# resolution constructs it, the container caches the canonical instance,
# and every later resolution — direct or nested inside another service —
# receives a COPY of that canonical instance (Mojo value semantics).
#
# The construction-time snapshot makes this observable: `AuditLog` captures
# the `AppConfig` revision it was built with. After the application changes
# the config, a rebuilt transient service would see the new revision, but
# its singleton `AuditLog` still reports the first one.
#
# Because consumers receive copies, a singleton is the right lifetime for
# immutable shared objects (configuration snapshots, caches keyed by value,
# parsers), not for mutable shared state.
#
# Run from the project root:
#
#     mojo run -I . examples/singleton_lifecycle/app.mojo
#

from mjdi import Container, Injectable, Inject, Registry
from mjdi.provider import provider_scope


struct AppConfig(Copyable):
    """Runtime value used as a construction-time release stamp."""

    var release: String

    def __init__(out self, var release: String):
        self.release = release^

    def __init__(out self, *, copy: Self):
        self.release = copy.release


struct AuditLog(Injectable, Copyable):
    """Shared audit sink; constructed exactly once per container."""

    var opened_at: Inject[AppConfig]

    def __init__(out self):
        self.opened_at = Inject[AppConfig]()

    def __init__(out self, *, copy: Self):
        self.opened_at = copy.opened_at.cloned()

    def stamp(self) -> String:
        return self.opened_at.value().release


struct BillingService(Injectable):
    """Transient consumer of the singleton audit log."""

    var audit: Inject[AuditLog]

    def charge(self, amount_cents: Int) -> String:
        return self.audit.value().stamp() + String(":charge-") + String(amount_cents)


def run_demo() raises -> String:
    """Proves one construction: the singleton keeps its first snapshot."""
    comptime app_registry = (
        Registry()
        .register_value[AppConfig]()
        .register[AuditLog, provider_scope.singleton]()
        .register[BillingService]()
    )
    var app = Container[type_of(app_registry)]()
    app.set_value[AppConfig](AppConfig("v1"))

    # First charge: builds the container's one and only AuditLog ("v1").
    var first = app.resolve[BillingService]().charge(100)

    # BillingService is transient, so it is rebuilt with the new config —
    # but its singleton dependency keeps the original snapshot.
    app.set_value[AppConfig](AppConfig("v2"))
    var second = app.resolve[BillingService]().charge(250)

    return first + String(" | ") + second


def main() raises:
    print(run_demo())
