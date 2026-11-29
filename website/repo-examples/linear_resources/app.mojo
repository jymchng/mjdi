# ===----------------------------------------------------------------------=== #
# Example 11: linear resources — transactions, file leases, lock tokens.
# ===----------------------------------------------------------------------=== #
# Resource-oriented use cases of linear services (P1-21): every resource
# is constructed in place, consumed by exactly one visitor, and destroyed
# explicitly right after the use — on the success path AND the error path.
#
# Demonstrated:
# - construction in place (the resolver-taking constructor);
# - single consumption (the visitor overload of resolve);
# - correct destruction exactly once (compile-enforced: a second destroy
#   is a compile error — see tests/compile_fail/cf_linear_double_destroy.mojo);
# - error-path cleanup (a visitor that fails still destroys the resource
#   and re-raises);
# - nested dependency cleanup (a linear resource whose own Inject
#   dependency is a cached singleton stays alive across uses — the
#   resource is released, the shared dependency is not);
# - the lifecycle trace of linear construction and destruction.
#
# Run from the project root:
#
#     mojo run -I . examples/linear_resources/app.mojo
#

from mjdi import (
    Container,
    DependencyResolver,
    Inject,
    Injectable,
    LinearService,
    Registry,
    mjdi_linear,
)
from mjdi.provider import provider_scope


struct PoolConfig(Copyable):
    """Runtime configuration for the connection pool (a value provider)."""

    var dsn: String

    def __init__(out self, var dsn: String):
        self.dsn = dsn^

    def __init__(out self, *, copy: Self):
        self.dsn = copy.dsn


struct ConnectionPool(Injectable, Copyable):
    """A shared pool the transactions borrow (a singleton)."""

    var config: Inject[PoolConfig]

    def __init__(out self):
        self.config = Inject[PoolConfig]()

    def __init__(out self, *, copy: Self):
        self.config = copy.config.cloned()

    def dsn(self) -> String:
        return self.config.value().dsn


@__annotation(mjdi_linear)
struct DbTransaction(LinearService):
    """A database transaction: constructed in place, committed once,
    destroyed exactly once."""

    var pool: Inject[ConnectionPool]

    def __init__(out self):
        self.pool = Inject[ConnectionPool]()

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        # Two-phase construction with the linear error-path discipline:
        # initialize every field, then populate; on failure destroy the
        # half-wired instance before re-raising.
        self.pool = Inject[ConnectionPool]()
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def commit(self, amount: Int) -> String:
        return String("commit:") + String(amount) + String(" on ") + self.pool.value().dsn()

    def destroy(deinit self):
        print("destroy: DbTransaction")


@__annotation(mjdi_linear)
struct FileLease(LinearService):
    """An exclusive file lease: released exactly once, even when the use
    fails mid-operation."""

    var label: String

    def __init__(out self):
        self.label = "unassigned"

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.label = "lease"
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def flush(self) -> String:
        return String("flushed:") + self.label

    def destroy(deinit self):
        print("destroy: FileLease")


@__annotation(mjdi_linear)
struct LockToken(LinearService):
    """A distributed lock token: visitor-based resolution, explicit
    destruction after the single use."""

    var label: String

    def __init__(out self):
        self.label = "unassigned"

    def __init__[R: DependencyResolver](out self, mut r: R) raises:
        self.label = "lock"
        try:
            self.populate_fields[R](r)
        except e:
            self^.destroy()
            raise e

    def hold(self) -> String:
        return String("held:") + self.label

    def destroy(deinit self):
        print("destroy: LockToken")


comptime resources_reg = (
    Registry()
    .register_value[PoolConfig]()
    .register[ConnectionPool, provider_scope.singleton]()
    .register[DbTransaction]()
    .register[FileLease]()
    .register[LockToken]()
)


def commit_txn(txn: DbTransaction) raises:
    """Single consumption of a transaction: commit, then mjdi destroys."""
    print("use:", txn.commit(100))


def use_lease(lease: FileLease) raises:
    """A lease use that fails mid-operation (the error-path discipline)."""
    print("use:", lease.flush())
    raise Error("io error during lease use")


def use_lock(token: LockToken) raises:
    """Single consumption of a lock token."""
    print("use:", token.hold())


def run_demo() raises -> String:
    """Runs the linear-resource showcase and returns the summary."""
    var app = Container[type_of(resources_reg), True]()
    app.set_value[PoolConfig](PoolConfig("pg-primary"))

    # 1) A transaction: constructed in place, lent once, destroyed.
    app.resolve[DbTransaction](commit_txn)

    # 2) A failing lease use: the resource is destroyed on the error path
    #    and the error propagates (the catch proves both).
    var lease_failure = String("not-raised")
    try:
        app.resolve[FileLease](use_lease)
    except e:
        lease_failure = String(e)
    print("error-path:", lease_failure)

    # 3) A lock token: normal single use.
    app.resolve[LockToken](use_lock)

    # 4) Nested dependency cleanup: the transaction's pool is a cached
    #    singleton that stays alive across linear uses — only the linear
    #    resources are destroyed per use.
    app.resolve[DbTransaction](commit_txn)
    print("pool-alive:", app.has_value[ConnectionPool]())

    return String("linear resources: txn committed twice, lease cleaned on error, lock released")


def main() raises:
    print(run_demo())
