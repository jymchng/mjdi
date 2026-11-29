# Linear resource patterns (P1-21 / P1-22)

Resource-oriented services — transactions, file leases, lock tokens,
external handles — are the natural fit for linear services: constructed
in place, consumed exactly once, destroyed explicitly. This page is the
pattern guide; `examples/linear_resources` is the runnable, tested
showcase (transactions, a file lease with a failing use, a lock token,
and a shared pool that outlives them).

## The pattern

```mojo snippet
from mjdi import Container, DependencyResolver, Inject, LinearService, Registry, mjdi_linear

@__annotation(mjdi_linear)
struct DbTransaction(LinearService):
    var pool: Inject[ConnectionPool]     # nested (non-linear) dependencies

    def __init__(out self):
        self.pool = Inject[ConnectionPool]()   # unresolved default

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
        return String("commit:") + String(amount)

    def destroy(deinit self):
        print("destroy: DbTransaction")   # the sanctioned release
```

```mojo snippet
def commit_txn(txn: DbTransaction) raises:
    # Single consumption: the visitor reads the service; mjdi destroys
    # it right after this returns.
    print("use:", txn.commit(100))

app.resolve[DbTransaction](commit_txn)
```

## The guarantees in play

- **Construction in place** — the resolver-taking constructor runs in
  the caller's storage; the value is never moved or copied.
- **Single consumption** — the visitor is a thin function taking the
  service by immutable borrow; it can read but not transfer.
- **Correct destruction, exactly once** — `destroy` runs immediately
  after the visitor returns. A second `destroy` is a compile error
  (compile-fail fixture `cf_linear_double_destroy`: *use of
  uninitialized value*).
- **Error-path cleanup** — a visitor that raises mid-use still gets the
  destroy: mjdi catches, destroys, and re-raises (`tests/` and the
  example pin the error-path marker).
- **Nested dependency cleanup** — the linear service's own `Inject`
  dependencies resolve through the container; destroying the linear
  resource does **not** release them (the shared pool stays cached and
  alive across transactions — the example prints `pool-alive: True`
  after two consumed transactions).

## Destruction diagnostics (P1-22)

| Failure mode | What happens | Where it is pinned |
|-------------|--------------|--------------------|
| Constructor failure | The two-phase discipline destroys the half-wired instance and re-raises | Example + tests |
| Visitor failure | Destroy runs on the error path, then the error propagates | `examples/linear_resources` (failing lease), tests |
| Double destruction attempt | **Compile error** — the consumed value is uninitialized | `cf_linear_double_destroy` |
| Incorrect consumption (by-value resolve) | Compile error — the `Movable & Deinitable` bounds exclude linear types from the value-returning overload | `cf_linear_resolve_non_linear` (family) |
| Destruction exactly once | Traced as `linear-destroy` on exactly one path per use | `tests/test_example_linear_resources` |

Compiler-represented failure modes (the table above) are enforced, not
policed at runtime: a linear value that has been destroyed cannot be
used again because the compiler rejects the read. This is the strongest
available guarantee and it is documented as such rather than simulated.

## When to use the pattern

Reach for a linear service when the resource has exclusive ownership
semantics you want the *compiler* to enforce — acquire, use once,
release exactly once. When sharing is fine, use a singleton; when
per-request isolation matters, use a scope (see
[Scopes and lifetimes](scopes-and-lifetimes.md)).

## Related

- [Linear services](linear-services.md) — the reference contract.
- [Lifecycle tracing](lifecycle-tracing.md) — the `linear-destroy`
  events.
- [Examples guide](examples-guide.md) — the linear_resources showcase.
