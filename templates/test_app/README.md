# test_app — the test application composition root

A mjdi test-suite skeleton: the production registry, test registries
derived from it by **override** (no duplicated registration code), value
inventories, expected-failure assertions, and statistics-based
lifetime checks.

## Structure

- `app.mojo` — the production graph (`Env` value → `Gateway`
  singleton → `Client` transient), the derived test registries
  (`with_double`, `with_transient_gateway`), a pre-built fake, and the
  self-testing `main`.

## Wiring decisions

| Registry | Derivation | Purpose |
|----------|-----------|---------|
| `production` | the shipped graph | the system under test |
| `with_double` | `.override_value[Gateway]()` | a pre-built fake replaces the provider (test doubles by value) |
| `with_transient_gateway` | `.override[Gateway]()` | lifetime surgery: the singleton becomes transient, asserted via `insertions=0` |

## Run

```bash
mojo run -I . templates/test_app/app.mojo
```

## Tests

The template *is* a test suite: inventories (`assert_value_inventory`,
`assert_missing_values`), startup validation (`assert_validate_runtime`),
expected failures (`assert_resolve_fails_with`), override precedence,
lifetime assertions through cache statistics (`assert_stats_line`), and
scope isolation through `with_scope` — all using the `mjdi.testing`
helper family documented in `docs/testing.md`.
