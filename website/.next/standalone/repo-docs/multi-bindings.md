# Multi-bindings: collections of implementations (P2-03)

`All[T]` resolves **every implementation of `T`** the registry declares —
unkeyed and keyed — in registration order (oldest first), as a
`List[T]` the consumer iterates:

```mojo snippet
struct Pipeline(Injectable):
    var handlers: All[EventHandler]

    def __init__(out self):
        self.handlers = All[EventHandler]()

    def dispatch(self) -> Int:
        var handled = 0
        for h in self.handlers.value():
            handled += h.handle()
        return handled
```

## The membership contract

- **Membership is statically known**: the registry type is the
  membership list. `app.count_all[T]()` reports it at compile time, and
  `graph_json` renders one edge per element.
- **Ordering is deterministic**: registration order, oldest first;
  unkeyed registrations precede keyed ones only in the sense that the
  chain order is the composition order. Reordering registrations
  reorders the collection — the order is part of the composition, never
  a runtime accident.
- **Empty collections are valid**: an abstraction with no providers
  yields an EMPTY collection — a documented, legitimate state for
  plugin-style sets. `All[T]` therefore never fails missing-provider
  validation and never hides a typo: inspect the composition with
  `graph_json` / `count_all[T]()` when a collection is unexpectedly
  empty.
- **Duplicates are not rejected**: registering two providers of the same
  type for a multi-binding set is *the feature*. The single-registration
  duplicate rule applies to the single-provider spellings
  (`register[T]` etc.), and keyed registrations still reject duplicate
  `(service, key)` pairs.

## Ownership and lifetimes

The collection is a `List` the consumer iterates and copies, so **the
element type must conform to `Copyable`** (`MJDI-E028` otherwise).
Lifetimes mix freely:

- a **transient** element constructs fresh per collection resolution;
- a **singleton/scoped** element is a copy of the canonical instance the
  resolving context caches (one construction per context, exactly like
  ordinary resolution);
- resolving inside a **scope** answers from the scope's caches.

Element dependency graphs participate in compile-time cycle detection
(cycles through elements are rejected like direct ones), and constructing
an element that re-enters the collection's own resolution is rejected at
runtime (`MJDI-R007`, with the resolution path).

## Individual resolution is unchanged

`All[T]` changes nothing for single-provider injection: `Inject[T]` and
`Inject[T, K]` resolve one implementation exactly as before. Use
`All[T]` when the consumer genuinely wants the set; use `Inject[T, K]`
when it wants one specific implementation.

## Custom resolvers

`DependencyResolver.resolve_all` has a raising default (`MJDI-R006`):
custom resolvers opt in deliberately, mirroring the optional
(`MJDI-R005`) and assisted (`MJDI-R008`) capability defaults. `Container`
and `Scope` walk their compile-time registry chains.

## Tests

`tests/test_multi.mojo` pins membership, ordering, empty collections,
mixed lifetimes, scope integration, and single-resolution compatibility;
`tests/compile_fail/cf_multi_not_copyable.mojo` pins the Copyable
rejection. The runner-gated example is `examples/plugin_pipeline/`
(multi-bindings + optional dependencies in a plugin pipeline).
