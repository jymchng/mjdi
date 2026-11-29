# Registry bundles (P2-08)

A bundle is a **reusable registry fragment**: a generic function (or a
named comptime fragment) that composes registrations over an arbitrary
base registry. Composition stays type-level and immutable — there is no
runtime module loading, no mutable registry, no hidden state.

```mojo snippet
from mjdi import Registry, Injectable
from mjdi.provider import ClassProvider, provider_scope
from mjdi.registry import ProviderChain, ProviderRegistry, RuntimeChain, add_provider

def with_logging[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Logger, provider_scope.transient], R]:
    return add_provider[ClassProvider[Logger, provider_scope.transient], R]()

def with_clock[R: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable](
    base: R,
) -> ProviderRegistry[ClassProvider[Clock, provider_scope.transient], R]:
    return add_provider[ClassProvider[Clock, provider_scope.transient], R]()

comptime app = with_clock(with_logging(Registry()))
```

## The two forms

1. **Generic bundle functions** — take any base `R` (bounded by
   `ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable`)
   and return the extended chain with a concrete descriptor on top. The
   return type is concrete, so the composition is fully type-level:
   validation, `graph_json`, and duplicate detection all see the real
   composed chain.
2. **Named comptime fragments** — a comptime registry value reused as
   the base of several compositions:

   ```mojo
   comptime logging = Registry().register[Logger]()
   comptime app1 = logging.register[UserService]()
   comptime app2 = logging.register[ReportService]()
   ```

   Registries are immutable values, so both applications share the
   fragment without aliasing or mutation.

## Composition order and collision policy

- **Order**: base first, additions on top, in call order — the same
  order the graph reports as registration order (relevant for
  multi-binding collections, which resolve in registration order).
- **Collisions**: the ordinary duplicate-provider rule. A bundle whose
  provider collides with the base's registration fails container
  construction with `MJDI-E004` — the same diagnostic as a direct
  duplicate. There is no silent shadowing and no automatic override; the
  `override` family (`docs/registry-overrides.md`) is the explicit
  replacement mechanism.
- **Overrides across bundles**: apply the override to the *composed*
  registry — `with_logging(Registry()).override_value[Logger]()` replaces
  the bundle-contributed provider for that application, leaving the
  fragment itself untouched.

## Integration

Bundles compose with every registration family: keyed registrations,
multi-binding members, assisted services, factories with declared
dependencies, and the third-party `use_*` family — a bundle function can
`add_provider` any descriptor the registry accepts, including
`KeyedClassProvider` / `KeyedValueProvider` / `KeyedFactoryProvider` and
`AssistedProvider` descriptors.

## Compile-time validation

Because a bundle application is an ordinary registry extension, the
composed chain validates exactly like a hand-written one: missing
providers, duplicates, lifetime conflicts, and Copyable requirements are
all checked at container construction. A bundle cannot "smuggle" an
invalid graph into an application.

## Tests

`tests/test_bundles.mojo` pins composition over arbitrary bases, the
collision policy, comptime-fragment reuse, and bundle + keyed/multi
integration; `tests/compile_fail/cf_bundle_collision.mojo` pins the
collision rejection. The runner-gated example is
`examples/bundled_modules/`.
