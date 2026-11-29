# mjdi starter templates

Four complete composition-root starter templates (P1-05). Each template
is a runnable, self-testing Mojo application: `app.mojo` holds the
services and the composition root (and asserts its own contract, ending
with `PASS templates/<name>`); this README family documents the structure,
the wiring choices, and how to build and run.

All templates run against Mojo 1.2.0 from the **project root** (or from
any directory with `mjdi/` and `templates/` side by side):

```bash
mojo run -I . templates/standard_app/app.mojo
mojo run -I . templates/cli_app/app.mojo
mojo run -I . templates/service_app/app.mojo
mojo run -I . templates/test_app/app.mojo
```

## The catalog

| Template | Shape | Demonstrates |
|----------|-------|--------------|
| [`standard_app`](standard_app/app.mojo) | Standard application | Value-provided config, singleton + transient services, a lifecycle-aware cache, `validate_runtime()` before work, `with_scope` request isolation, `close()` shutdown |
| [`cli_app`](cli_app/app.mojo) | CLI application | Options as a value provider, per-command services, runtime command dispatch, scope-guarded invocations, lifecycle-aware exit report |
| [`service_app`](service_app/app.mojo) | Long-running service | Startup health via `post_construct`, container-owned singletons vs scoped per-request state, error-path scope cleanup through guards, `pre_destruct` at shutdown |
| [`test_app`](test_app/app.mojo) | Test application | Production registry + derived test registries (`override_value` double, `override` lifetime surgery), value inventories, expected-failure assertions, statistics-based lifetime checks |

## Project structure

A template is designed to be copied as your application skeleton:

```
your_app/
├── app.mojo      # services + the composition root (registry, container)
└── README.md     # structure, build, and run instructions
```

When the application outgrows one file, split along the same seams the
templates use — services in one module, the composition root
(`Registry()...register...` + `Container`) in another — and import the
service module from the root. `mojoproject.toml` from the mjdi repository
pins the toolchain; templates are framework-neutral (no HTTP, CLI, or
logging dependencies — only mjdi and the standard library).

## What every template includes

- a **registry definition**: the compile-time `Registry().register*` chain
  that encodes the provider set (validated when the container is built);
- **injectable services** with `Inject[T]` dependency declarations;
- **dependency registration** across provider kinds (class/value, with
  lifetimes where the template calls for them);
- **container initialization** plus runtime value configuration;
- **value registration** through `register_value` + `set_value`;
- **scope usage** through the `with_scope` lexical guard;
- **lifecycle management** (`InjectableLifecycle` hooks where the
  template owns releasable state);
- **error handling**: startup validation failures and error-path scope
  cleanup;
- **shutdown handling**: explicit `close()` with `pre_destruct`;
- **build/run instructions** (this README family);
- **tests**: each template's `app.mojo` is self-testing (built-in
  assertions plus the runner's `PASS` marker), and
  `scripts/run_tests.sh` executes all four.
