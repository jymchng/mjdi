# cli_app — the CLI application composition root

A command-line tool skeleton: parsed options as a value provider,
per-command services, and scope-guarded invocations. mjdi is a DI
library, not a CLI framework — argv parsing stays application code; the
template shows where the parsed values plug in.

## Structure

- `app.mojo` — `CliOptions` (value) → `Reporter` (singleton), the
  `list`/`show` commands (transient), an `ExitReport` (singleton,
  lifecycle-aware), the compile-time `cli_registry`, and `main`
  (startup → two guarded invocations → shutdown).

## Wiring decisions

| Service | Provider | Why |
|---------|----------|-----|
| `CliOptions` | `register_value` | the parsed flags/argv arrive at runtime |
| `Reporter` | `register[T, singleton]` | one canonical output policy shared by commands |
| `ListCommand`/`ShowCommand` | `register[T]` (transient) | fresh per invocation; chosen by runtime dispatch |
| `ExitReport` | `register[T, singleton]` + lifecycle | finalized (`pre_destruct`) at the single shutdown |

## Run

```bash
mojo run -I . templates/cli_app/app.mojo
```

## Tests

Self-testing: the verbose flag flow and both command outputs are
asserted in `main`; the runner checks the `PASS` marker.
