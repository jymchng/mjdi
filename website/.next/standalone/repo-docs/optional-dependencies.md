# Optional dependencies (P2-04)

`OptionalInject[T]` declares a dependency the application can run
without. Absence is an explicit runtime state — **never** a validation
failure, and **never** a hidden construction error:

```mojo snippet
struct UserService(Injectable):
    var telemetry: OptionalInject[Metrics]

    def __init__(out self):
        self.telemetry = OptionalInject[Metrics]()

    def status(self) -> String:
        if self.telemetry.present():
            return String("telemetry:") + self.telemetry.value().sink()
        return String("telemetry:off")
```

## The three rules (all test-pinned)

1. **A missing provider yields an explicit absence.**
   `present()` returns `False`, and reading `value()` while absent aborts
   with a diagnostic — the same unpopulated-marker discipline as
   `Inject[T]`. Validation passes: optional dependencies never fail
   missing-provider validation by design (`MJDI-E007` is unreachable
   through the wrapper).
2. **A present provider constructs through its ordinary provider.** The
   optional wrapper resolves the dependency through the same compile-time
   machinery as `Inject[T]` — its provider kind, lifetime, and cache
   ownership are unchanged.
3. **Construction failures still propagate.** An optional dependency
   must not silently hide construction errors: if the provider exists and
   its construction raises, the error surfaces unchanged at the resolve
   site. Optionality applies to *registration absence*, not to failures.

## Keyed optionals

`OptionalInject[T, K]` combines with keyed registrations: absence of the
`(service, key)` pair yields `None`; presence resolves it:

```mojo snippet
comptime reg = (
    Registry()
    .register_keyed_value[Telemetry, TelemetryKey]()
    .register[Consumer]()
)
# supply the runtime value:
app.set_value[Keyed[Telemetry, TelemetryKey]](Keyed[Telemetry, TelemetryKey](Telemetry("kotel")))
```

## Scope integration

Resolving through a `Scope` answers from the scope's registry view:
`scope.resolve_optional[T]()` returns `None` when nothing provides `T`,
and constructs through the scope's providers when something does.

## Interactions

- **Required dependencies stay required**: `OptionalInject` never
  weakens `Inject[T]` — a missing required provider still fails the
  build (`cf_missing_provider.mojo`).
- **Qualifiers**: the second parameter selects a keyed registration
  exactly like `Inject[T, K]`.
- **Multi-bindings**: `All[T]` is for sets; `OptionalInject[T]` is for
  zero-or-one. An empty `All[T]` and an absent optional are both
  documented no-provider states.
- **Cycles**: a *present* optional constructs through its provider, so
  cycles through optional dependencies are detected exactly like ordinary
  ones (`cycle_path_from` continues the walk).

## Custom resolvers

`DependencyResolver.resolve_optional` has a raising default
(`MJDI-R005`): a custom resolver that has not opted in never silently
reports absence. `Container` and `Scope` answer the question from their
compile-time registries — absent providers compile to a `None` return
with no runtime probing.

## Tests

`tests/test_optional.mojo` pins the three rules, keyed optionals, and
scope integration. The runner-gated example is
`examples/plugin_pipeline/` (optional plugin dependencies).
