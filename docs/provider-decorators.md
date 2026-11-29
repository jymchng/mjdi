# Provider decorators (P2-05)

A `ProviderDecorator` wraps a provider with **cross-cutting behavior**
(metrics, tracing, caching, validation) without changing the wrapped
provider's type, dependency graph, or ownership rules. Decorators are
compile-time configured types with no runtime state of their own — the
state a decorator needs lives in registered services, resolved through
the same container.

```mojo snippet
struct RecordingDecorator(ProviderDecorator):
    @staticmethod
    def resolution_started[C: ProviderContext](mut c: C) raises -> None:
        record[C](c, "started")

    @staticmethod
    def resolution_succeeded[C: ProviderContext](mut c: C) raises -> None:
        record[C](c, "succeeded")

    @staticmethod
    def resolution_failed[C: ProviderContext](mut c: C, cause: String) raises -> None:
        record[C](c, "failed:" + cause)

comptime reg = (
    Registry()
    .register_factory[AuditTrail, fresh_audit, provider_scope.singleton]()
    .register_decorated[Greeter, RecordingDecorator]()
)
```

## The hook contract

| Hook | Fires | Default |
|------|-------|---------|
| `resolution_started(c)` | before the wrapped provider resolves | no-op |
| `resolution_succeeded(c)` | after the wrapped provider produced an instance | no-op |
| `resolution_failed(c, cause)` | after the wrapped provider raised — the error still propagates unchanged | no-op |

All three hooks are trait methods with defaults, so a decorator
implements only what it needs. Hooks receive the **resolution context**
`c` — the active resolver — so a decorator can resolve its own
dependencies (a metrics sink, a tracing collector) exactly like any
consumer. The context implements the full `ProviderContext` capability
set, including the singleton cache methods.

## Stateful sinks: the copy-modify-write pattern

Decorators carry no state (compile-time configured types cannot), and
Mojo's value semantics mean a resolved singleton hands out *copies*. The
supported pattern for accumulating state routes it through a registered
singleton with copy-modify-write:

```mojo snippet
@inline(.always)
def record[C: ProviderContext](mut c: C, label: String) raises -> None:
    var audit = c.resolve[AuditTrail]()
    audit.note(label)
    c.cache_singleton[AuditTrail](audit^)
```

The container's singleton cache is the mutable state; the updated
instance is cached back, so the event survives the resolution that
produced it. This pattern is pinned by `tests/test_decorator.mojo`.

## Ordering and nesting

Registration applies **one decorator per registration call**; composing
several behaviors means several decorated registrations (or a decorator
whose hooks resolve further decorated services). Hook execution order for
one decorated resolution is: `started` → the wrapped provider's
construction → `succeeded` (or `failed`). There is no decorator-chain
reordering: mjdi does not stack multiple decorators on one registration —
compose behaviors through hook bodies instead.

## What is preserved

- **Type information**: `register_decorated[T, D, scope]()` registers `T`
  — consumers resolve plain `T` and see plain `T`.
- **Kind and scope**: the decorated class provider keeps the requested
  lifetime (`register_decorated[Greeter, D, provider_scope.singleton]()`
  caches the wrapped construction; the hooks fire per resolution);
  `register_decorated_factory[T, make_t, D, scope]()` decorates the
  factory spelling.
- **Ownership and destruction**: the wrapped provider's construction and
  cleanup semantics are untouched — decorators never wrap destruction.
- **Graph validation**: the decorated registration validates like the
  undecorated one, and graph exports report the service (the decoration
  is runtime behavior, not a graph edge).

## Failure propagation

A wrapped provider's failure fires `resolution_failed` **first**, then
propagates unchanged — the failure mode is never swallowed by a
decorator. Pinned by the failing-factory section of
`tests/test_decorator.mojo`.

## Overhead and performance

The decorator adds three comptime-dispatched hook calls around a
resolution. With default no-op hooks the calls are inlined away
(`@inline(.always)` helpers); a decorator with real hook bodies pays the
body's cost per resolution. There is no per-registration runtime setup
and no allocation beyond what the hook bodies themselves do. See
`docs/performance.md` for the benchmark suite.

## Tests

`tests/test_decorator.mojo` pins hook order, the stateful-sink pattern,
failure propagation, and singleton/scoped lifetime interactions. Compile-time
rejections for invalid decorated registrations are enforced by the same
duplicate/validity guards as the plain family.
