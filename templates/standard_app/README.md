# standard_app — the standard application composition root

The canonical mjdi application skeleton: configuration as a value
provider, a shared singleton logger, a transient worker, a
lifecycle-aware cache, and one explicit shutdown.

## Structure

- `app.mojo` — `AppConfig` (value) → `Logger` (singleton) → `Worker`
  (transient), plus `JobCache` (singleton, `InjectableLifecycle`), the
  compile-time `app_registry`, and `main` (startup → request → shutdown).

## Wiring decisions

| Service | Provider | Why |
|---------|----------|-----|
| `AppConfig` | `register_value` | runtime configuration: supplied with `set_value` at startup, mirrored into scopes |
| `Logger` | `register[T, singleton]` | shared by every worker; one canonical construction |
| `Worker` | `register[T]` (transient) | fresh instance per resolution |
| `JobCache` | `register[T, singleton]` + `InjectableLifecycle` | warmed in `post_construct` after wiring; flushed in `pre_destruct` at `close()` |

## Run

```bash
mojo run -I . templates/standard_app/app.mojo
```

Output: `startup: runtime validation passed`, the processed request
line, `shutdown: job cache flushed`, `shutdown: container closed`, and
`PASS templates/standard_app` (the built-in self-test).

## Tests

The template is self-testing: `main` asserts the warmed cache and the
runner (`scripts/run_tests.sh`) verifies the `PASS` marker and a
non-zero-free exit. Copy the skeleton and extend the assertions with
`mjdi.testing` helpers (`assert_validate_runtime`, `assert_stats_line`,
…).
