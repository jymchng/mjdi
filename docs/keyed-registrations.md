# Keyed and qualified registrations (P2-01 / P2-02)

Multiple implementations of one abstraction coexist under **compile-time
key types**. A key is an ordinary empty marker struct — no strings, no
runtime lookup, no ambiguity: the registry type encodes every
`(service, key)` pair, so duplicate pairs and missing providers fail the
build like any other registration problem.

```mojo snippet
struct PrimaryDatabaseKey:
    pass

struct AnalyticsDatabaseKey:
    pass

comptime reg = (
    Registry()
    .register_keyed[Database, PrimaryDatabaseKey]()
    .register_keyed[Database, AnalyticsDatabaseKey]()
)
```

## Declaring a qualified dependency

The second parameter of `Inject` selects the registration — the
**qualifier**. `Inject[T]` is `Inject[T, DefaultKey]`, the unkeyed
spelling, and remains fully backward compatible; there is exactly one
qualifier system, not two.

```mojo snippet
struct ReportService(Injectable):
    var primary: Inject[Database, PrimaryDatabaseKey]
    var analytics: Inject[Database, AnalyticsDatabaseKey]

    def __init__(out self):
        self.primary = Inject[Database, PrimaryDatabaseKey]()
        self.analytics = Inject[Database, AnalyticsDatabaseKey]()

    def query(self) -> String:
        return self.primary.value().query() + "|" + self.analytics.value().query()
```

Resolving a keyed service directly goes through the `Keyed[T, K]`
provider kind:

```mojo snippet
var db = app.resolve[Keyed[Database, PrimaryDatabaseKey]]()
```

## Registration family

| Registration | Provider kind | Lifetime rules |
|--------------|---------------|----------------|
| `register_keyed[T, K, scope]()` | class | same as `register[T, scope]()` (transient default; cached scopes require `Copyable`) |
| `register_keyed_value[T, K]()` | value | runtime value supplied with `set_value[Keyed[T, K]](Keyed[T, K](v))` |
| `register_keyed_factory[T, K, make_t, scope]()` | factory | same as `register_factory[T, make_t, scope]()` |

Every diagnostic that applies to the unkeyed family applies here with the
keyed spelling: duplicates (`MJDI-E004`), Copyable requirements
(`MJDI-E002`), scoped-from-container (`MJDI-R001`), unset values
(`MJDI-R002`), and factory failures (`MJDI-R004`) all name the
`(service, key)` pair.

## Compile-time guarantees

- **Duplicate (service, key) pairs are rejected** at registration
  (`MJDI-E004`, keyed variant). Two implementations under *different*
  keys never collide.
- **`DefaultKey` is reserved** for unkeyed registrations
  (`MJDI-E023`): `register_keyed[T, DefaultKey]()` fails the build.
- **Missing qualified providers fail validation** (`MJDI-E021`,
  reported from the registration walk and from graph validation — one
  condition, one ID, two report variants).
- **Unkeyed resolution never matches keyed registrations.** An
  abstraction registered only under keys cannot be resolved with the
  plain `Inject[T]` spelling — ambiguity is impossible by construction.
  The missing-provider message (`MJDI-E007`) then carries a
  **keyed-registrations hint** naming the keys that exist, so the fix is
  the qualified spelling instead of a blind registration.
- **Lifetimes are preserved**: keyed singletons cache one canonical
  instance per owning context exactly like unkeyed ones; keyed scoped
  providers must be resolved through a `Scope`.

## Graph integration

`graph_json`, `graph_dot`, and `explain_resolution` report keyed
registrations with their keys, and qualified dependencies produce edges
to the selected `(service, key)` provider — the selected graph is always
the composed registry type, inspectable before the container runs.

## When to use it

Use keyed registrations when several implementations of one abstraction
must coexist (primary vs. analytics databases, per-region
configurations, named feature implementations). Do not use keys to model
*collections* — `All[T]` resolves every implementation in registration
order (`docs/multi-bindings.md`); do not use keys to model *absence* —
`OptionalInject[T, K]` handles optional providers
(`docs/optional-dependencies.md`).

## Tests

`tests/test_keyed.mojo` pins the resolution, lifetime, value-slot, and
diagnostic contracts; the negative paths are pinned by
`tests/compile_fail/cf_duplicate_keyed.mojo`,
`cf_reserved_key.mojo`, `cf_unkeyed_with_keyed_only.mojo`,
`cf_missing_qualified.mojo`, and `cf_keyed_cached_not_copyable.mojo`.
The runner-gated example is `examples/keyed_providers/`.
