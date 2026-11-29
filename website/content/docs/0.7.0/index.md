# mjdi Documentation

Welcome to the documentation for **mjdi**, the compile-time-first dependency
injection library for Mojo 1.2.0. Every document in this set describes the
**implemented, tested** behavior of the library — not a design target. Claims
about compiler behavior are backed by experiments in `experiments/` and
cataloged in [`technical-investigation.md`](technical-investigation.md).

The release these documents describe: **mjdi 0.7.0** against
`mojo 1.2.0 (2016d0cd)`. See [`changelog.md`](changelog.md) for the release
history.

## The documentation map

### Start here

| Document | What it covers |
|----------|----------------|
| [Getting started](getting-started.md) | Installing Mojo, getting mjdi, your first wired application, running the examples and the test suite. |
| [Tutorial](tutorial.md) | Build a complete application step by step — every provider kind, every lifetime, with verified output at each stage. |
| [Core concepts](core-concepts.md) | The vocabulary and the mental model: services, providers, scopes, registries, containers, and the compile-time/runtime split. |

### Everyday use

| Document | What it covers |
|----------|----------------|
| [Usage guide](usage.md) | The concise practical guide: declaring services, all four provider kinds, scopes, custom construction, the error model. |
| [Providers](providers.md) | Deep dive on class, value, factory, and alias providers — semantics, constraints, selection guide. |
| [Third-party types](third-party.md) | The `use_*` family: wiring structs you do not own (`use_value`, `use_provider`) with every lifetime. |
| [Scopes and lifetimes](scopes-and-lifetimes.md) | Transient, singleton, and scoped behavior in full: caching, copies, `create_scope()`, `close_scope()`. |
| [Dependency declaration](dependency-declaration.md) | `Inject[T]` in depth: `value()`, `is_resolved()`, `cloned()`, nested graphs, and the immutable-reference rule. |
| [Linear services](linear-services.md) | `@__annotation(mjdi_linear)` linear types: construct-in-place, single use through the `resolve[T](visitor)` overload, explicit `destroy`, and the trait-bound/where-clause overloads that keep linear values out of caching lifetimes. |
| [Injectable](injectable.md) | The `Injectable` contract: two-phase construction, requirements, and overriding `create()`. |
| [Lifecycle hooks](lifecycle.md) | The `InjectableLifecycle` contract: `post_construct` after wiring, `pre_destruct` before mjdi releases a cached instance (`close()` / `close_scope()`), and the deliberate exclusions. |
| [Patterns and best practices](patterns.md) | Composition roots, configuration, shared state, ports and adapters under value semantics, anti-patterns. |
| [FAQ](faq.md) | Short answers to the questions that come up most often. |

### Correctness and errors

| Document | What it covers |
|----------|----------------|
| [Compile-time validation](compile-time-validation.md) | Everything mjdi rejects before your program runs, when the checks fire, and the detection boundaries. |
| [Diagnostics](diagnostics.md) | The complete catalog of compile-time errors, runtime raises, and aborts — exact message text and how to fix each. |
| [Ownership and memory](ownership-and-memory.md) | Who owns which instance, `Copyable` requirements, destruction, and why disposal is explicit (the opt-in lifecycle hooks). |

### Reference

| Document | What it covers |
|----------|----------------|
| [API reference](api-reference.md) | Every public symbol: signatures, bounds, semantics, and errors. |
| [Documentation website](docs-website.md) | The website serving this set: versioned URLs, copy-as-markdown, raw endpoints, search, version switcher. |
| [Examples guide](examples-guide.md) | The ten example applications: what each teaches, how to run it, how its test verifies it. |
| [Testing](testing.md) | The test suite, compile-fail fixtures, golden outputs, and the static coverage methodology and its 95% gate. |
| [MCP server](mcp-server.md) | The `/api/mcp` Model Context Protocol endpoint: transport, tools, resources, error model, client configuration. |
| [Changelog](changelog.md) | Release history. |

### Design and internals

| Document | What it covers |
|----------|----------------|
| [Architecture](architecture.md) | Components, the compile-time/runtime split, the registry chain, dispatch mechanics, design rationale. |
| [Technical investigation](technical-investigation.md) | The compiler-feature verification matrix (33 verified/unsupported rows plus implementation findings) behind every design decision. |
| [Known limitations](known-limitations.md) | What Mojo 1.2.0 cannot express, the workarounds, and every deviation from the product requirements. |
| [Acceptance criteria](acceptance-criteria.md) | The status of every product requirement and functional requirement. |

## Suggested reading paths

- **New to dependency injection:** [Core concepts](core-concepts.md) →
  [Getting started](getting-started.md) → [Tutorial](tutorial.md) →
  [Usage guide](usage.md).
- **Experienced with DI, new to Mojo:** [Getting started](getting-started.md)
  → [Core concepts](core-concepts.md) (focus on the value-semantics sections)
  → [Providers](providers.md) → [Ownership and memory](ownership-and-memory.md).
- **Building an application now:** [Tutorial](tutorial.md) →
  [Patterns and best practices](patterns.md) →
  [Diagnostics](diagnostics.md) (keep it open while the compiler talks to you).
- **Evaluating mjdi:** [Core concepts](core-concepts.md) →
  [Known limitations](known-limitations.md) →
  [Acceptance criteria](acceptance-criteria.md) → [FAQ](faq.md).
- **Contributing to mjdi:** [Architecture](architecture.md) →
  [Technical investigation](technical-investigation.md) →
  [Testing](testing.md) → [Compile-time validation](compile-time-validation.md).

## Where the truth lives

- **Behavior** is defined by the source in `mjdi/` and pinned by the test suite
  (`tests/`, driven by `scripts/run_tests.sh`; 54/54 checks pass on
  Mojo 1.2.0).
- **Coverage claims** come from `scripts/coverage_report.py` (library API
  surface: 265/265 declarations, 100%) and `scripts/example_coverage.py`
  (example declarations: 88/88, 100%), both gated at 95%.
- **Compiler claims** are backed by `experiments/exp1` through `exp7` and the
  compile-fail fixtures in `tests/compile_fail/`.
- If a document and the code ever disagree, the code and its tests win —
  please report the doc issue.
