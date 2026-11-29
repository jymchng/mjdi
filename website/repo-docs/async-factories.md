# Async factories: feasibility decision (P2-06)

**Status: deferred, with compiler evidence.** No async API is part of the
mjdi public surface in 0.10.0. This note records what the target compiler
actually provides, why an async factory cannot honor mjdi's contracts on
it, and the conditions that would reopen the decision.

## What the compiler provides (`mojo 1.2.0 (2016d0cd)`)

The investigation (`experiments/exp11_async_feasibility.mojo`, probes
executed 2026-11-24) found:

1. **`async def` / `await` exist but are explicitly experimental.**
   Compiling any `async def` emits the compiler's own warning:
   *"async/await support in Mojo is experimental and unstable, there are
   many known issues. Please do not use it in production and do not
   expect correctness."* mjdi does not build guarantees on a feature the
   compiler itself disclaims.
2. **Trivial await executes.** A value-returning async call chain
   (`await outer()`) ran and produced correct results — there is a
   default driver for the trivial case.
3. **Error propagation across `await` is broken on this build.** A
   raising async function awaited inside `try/except` fails to lower:
   `'pop.cast_from_builtin' op cannot convert to scalar dtype bool from
   '!kgen.scalar<bool>'` → `failed to lower module to LLVM IR`. The mjdi
   factory contract (`MJDI-R004` — failures propagate as raisable errors
   with the preserved cause) **cannot be honored across await**.
4. **No cancellation or scheduling primitives.** There is no task handle,
   cancellation token, or structured-concurrency API in the module
   surface; P2-06's cancellation and cleanup-after-cancellation
   requirements have nothing to bind to.
5. **No concurrent-resolution story.** The runtime contract is
   single-threaded per container (`docs/concurrency.md`); the compiler
   ships no threading or task primitives to change that.

## The decision

An async factory provider requires (a) reliable error propagation across
await, (b) defined cancellation and cleanup semantics, and (c) a
stability contract. None of the three exists on the target compiler.
Shipping a partial async abstraction — one that worked for the
happy path and silently had no failure story — would violate the
project's rule that compile-time and runtime claims must be demonstrated.
**Deferred.**

## What ships instead

- The synchronous factory family (`register_factory`,
  `register_factory_with_deps`) with the raisable-failure contract
  (`MJDI-R004`) — the failure mode works and is test-pinned.
- Assisted injection (`docs/assisted-injection.md`) for runtime
  construction parameters.

## Reopen criteria

The decision is reopened when a compiler release provides:

1. stable async/await (no correctness disclaimer in the compiler's own
   diagnostics);
2. working error propagation across await (verified by re-running
   experiment 11's probe 3);
3. documented scheduling/cancellation primitives with defined cleanup
   semantics.

Re-run `experiments/exp11_async_feasibility.mojo` on the new compiler and
record the outcomes in the technical-investigation matrix before
designing the API.

## Related limitations

- `docs/known-limitations.md` §8 — the documented limits that shaped 0.9.0.
- `docs/concurrency.md` — the single-threaded runtime contract.
- `docs/borrowed-providers.md` — the sibling P2-11 feasibility decision.
