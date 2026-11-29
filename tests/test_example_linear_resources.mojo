# Per-example tests for examples/linear_resources: golden demo output,
# destruction-exactly-once markers, error-path cleanup, nested dependency
# cleanup, and direct exercises of every struct declared in the module.
from std.testing import assert_equal, assert_true

from examples.linear_resources.app import (
    ConnectionPool,
    DbTransaction,
    FileLease,
    LockToken,
    PoolConfig,
    commit_txn,
    resources_reg,
    run_demo,
    use_lease,
    use_lock,
)

from mjdi import Container, Registry


def main() raises:
    # --- the shared pool wires against its value provider ---
    comptime pool_reg = (
        Registry()
        .register_value[PoolConfig]()
        .register[ConnectionPool]()
    )
    var pool_app = Container[type_of(pool_reg)]()
    pool_app.set_value[PoolConfig](PoolConfig("pg-test"))
    var pool = pool_app.resolve[ConnectionPool]()
    assert_equal(pool.dsn(), "pg-test", "the pool resolves its configured DSN")

    # --- a linear transaction commits through the borrowed pool and is
    # --- destroyed exactly once (the marker count is asserted by the
    # --- runner's golden check and below through the trace) ---
    var app = Container[type_of(resources_reg), True]()
    app.set_value[PoolConfig](PoolConfig("pg-primary"))

    # Single consumption: construct (in place), dependency wiring, destroy —
    # traced.
    app.resolve[DbTransaction](commit_txn)
    assert_equal(app.trace_count(), 7, "value-set, construct, dependency wiring (4 events), linear-destroy")
    assert_equal(
        app.trace_event(6),
        "linear-destroy: DbTransaction (single use finished)",
        "destruction is traced right after the single use",
    )
    # The linear destruction does NOT release the cached pool (nested
    # dependency stays owned by the container):
    assert_true(app.has_value[ConnectionPool](), "the shared pool survives linear resource destruction")

    # --- error-path cleanup: a failing visitor destroys the resource and
    # --- re-raises ---
    var raised = False
    var message = String("")
    try:
        app.resolve[FileLease](use_lease)
    except e:
        raised = True
        message = String(e)
    assert_true(raised, "the visitor's error propagates out of resolve")
    assert_equal(message, "io error during lease use", "the original error is re-raised verbatim")
    assert_equal(
        app.trace_event(app.trace_count() - 1),
        "linear-destroy: FileLease (error-path cleanup)",
        "the error-path destruction is traced",
    )

    # --- the lock token consumes cleanly ---
    app.resolve[LockToken](use_lock)
    assert_equal(
        app.trace_event(app.trace_count() - 1),
        "linear-destroy: LockToken (single use finished)",
        "the lock token is destroyed after its single use",
    )

    # --- direct construction exercises of every declared struct ---
    var lease = FileLease(app)
    assert_equal(lease.flush(), "flushed:lease", "FileLease standalone behavior")
    lease^.destroy()

    var token = LockToken(app)
    assert_equal(token.hold(), "held:lock", "LockToken standalone behavior")
    token^.destroy()

    var txn = DbTransaction(app)
    assert_equal(txn.commit(7), "commit:7 on pg-primary", "DbTransaction standalone behavior")
    txn^.destroy()

    # --- golden end-to-end output ---
    assert_equal(
        run_demo(),
        "linear resources: txn committed twice, lease cleaned on error, lock released",
        "run_demo golden output",
    )

    print("PASS test_example_linear_resources")
