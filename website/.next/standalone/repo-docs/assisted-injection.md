# Assisted injection (P2-07)

Assisted injection passes **runtime construction parameters** to a
service while its graph dependencies stay compile-time declared and
validated. The runtime parameter is explicit at every step — it is never
 smuggled into the Registry as a hidden registration.

```mojo snippet
struct ConnParam(Copyable, Movable, Deinitable):
    var url: String
    def __init__(out self, url: String):
        self.url = url

struct Report(Injectable):
    var conn: Assisted[ConnParam]
    var repo: Inject[Repo]          # still compile-time validated

    def __init__(out self):
        self.conn = Assisted[ConnParam]()
        self.repo = Inject[Repo]()

def make_report(cfg: ConnParam) raises -> Report:
    var r = Report()
    r.conn = Assisted[ConnParam](cfg)
    return r

comptime reg = Registry().register[Repo]().register_assisted[Report, ConnParam, make_report]()
var app = Container[type_of(reg)]()

# the runtime parameter is supplied here, at the construction site:
var report = app.assisted[Report, ConnParam](ConnParam("postgres://prod"))
```

## The contract

- **Graph dependencies vs. runtime parameters**: `Inject[T]` fields
  resolve through the container's compile-time-validated graph exactly
  like any class provider; the single `Assisted[P]` field receives the
  runtime parameter. The two worlds never mix — the parameter type `P` is
  part of the registration (`register_assisted[T, P, factory]`), visible
  in the provider descriptor, and never registered as a provider.
- **Assisted services are transient by construction**: the parameter is
  per-construction input, so there is nothing to cache. The constructed
  instance is owned by the caller.
- **The factory runs at construction time**: the application calls
  `assisted[T](param)` (or `resolve_assisted`), the descriptor constructs
  the instance through the factory, and mjdi populates the service's
  `Inject` fields through the ordinary dependency-population contract
  (`post_construct` participates as usual).

## Rejections (all compile-time except the abort)

| Condition | Diagnostic |
|-----------|------------|
| `resolve[T]()` on an assisted service — the parameter is mandatory | `MJDI-E026` |
| `assisted[T](param)` on a non-assisted provider — construction takes no parameter | `MJDI-E030` |
| assisted service not conforming to `Injectable` (the post-wiring contract) | `MJDI-E024` |
| reading an `Assisted[P]` field that was never populated (direct construction) | `MJDI-A002` (abort) |
| the service is not registered at all | `MJDI-E011` |

## Scopes and custom resolvers

`Scope.assisted[T](param)` constructs in the scope (the scope's resolver
serves the `Inject` fields). The
`DependencyResolver.resolve_assisted` capability has a raising default
(`MJDI-R008`): custom resolvers opt in deliberately, mirroring
`resolve_optional` (`MJDI-R005`) and `resolve_all` (`MJDI-R006`).

## Ownership and borrowing semantics

`Assisted[P]` owns its parameter (a moved-in value). Reading `value()`
returns a reference into the wrapper's slot for the wrapper's lifetime —
the same discipline as `Inject[T].value()`. The parameter type must be
`Movable & Deinitable`; copies for downstream consumers are the caller's
decision (`P` may be `Copyable`).

## When to use it

Use assisted injection for request-scoped inputs (connection strings,
tenant ids, per-request configuration) that cannot exist at composition
time. Do not use it for values a provider could register (use value
providers), and do not turn runtime inputs into hidden registry
registrations — that would defeat the compile-time graph.

## Tests

`tests/test_assisted.mojo` pins construction, dependency wiring, scope
use, and failure propagation; `tests/compile_fail/cf_assisted_resolve.mojo`
and `cf_assisted_non_assisted.mojo` pin the spelling rejections;
`tests/crash_expected/crash_assisted_unpopulated.mojo` pins the abort.
The runner-gated example is `examples/assisted_reports/`.
