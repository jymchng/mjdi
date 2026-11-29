# service_app — the long-running service composition root

A daemon-style skeleton: startup health through `post_construct`,
container-owned singletons versus scoped per-request state, guarded
request scopes (failing requests never leak), and `pre_destruct` at
shutdown.

## Structure

- `app.mojo` — `ServiceConfig` (value), `Connection` (singleton,
  lifecycle: handshake in `post_construct`, closed in `pre_destruct`),
  `RequestScope` (scoped per request), `Handler` (transient), the
  compile-time `service_registry`, and `main` (startup → serve →
  failure isolation → shutdown).

## Wiring decisions

| Service | Provider | Why |
|---------|----------|-----|
| `ServiceConfig` | `register_value` | runtime configuration |
| `Connection` | `register[T, singleton]` + lifecycle | long-lived, resolved once at startup from the container |
| `RequestScope` | `register[T, scoped]` | one canonical instance per `with_scope` request |
| `Handler` | `register[T]` (transient) | fresh per request |

Note the ownership split: steady-state shared services are resolved from
the **container** (a singleton resolved *through* a scope caches in that
scope — see `docs/scopes-and-lifetimes.md`); only per-request state is
scope-resolved. Failing requests still close their scope through the
`with_scope` guard (error-path cleanup).

## Run

```bash
mojo run -I . templates/service_app/app.mojo
```

## Tests

Self-testing: startup health, request output, failure isolation, and
the shutdown marker are asserted in `main`; the runner checks the
`PASS` marker.
