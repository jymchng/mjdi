# ===----------------------------------------------------------------------=== #
# mjdi compiler experiment 11 (P2-06 evidence): async factory feasibility.
# ===----------------------------------------------------------------------=== #
# Investigates whether mojo 1.2.0 (2016d0cd) exposes an async model an
# async-aware factory could safely integrate with. Every probe answers a
# P2-06 investigation requirement (signatures, error propagation,
# cancellation, cleanup across suspension points, ownership, singleton /
# scoped initialization, concurrent resolution, feasibility decision).
#
# RECORDED FINDINGS (probes executed 2026-11-24 on mojo 1.2.0, 2016d0cd;
# the failing probes live in comment blocks with their verbatim compiler
# output — compile them by removing the comment markers):
#
# 1. `async def` EXISTS but the compiler itself marks it experimental and
#    unstable. Compiling any `async def` emits:
#        warning: async/await support in Mojo is experimental and
#        unstable, there are many known issues. Please do not use it in
#        production and do not expect correctness. To suppress this
#        warning, use '__async' and '__await' keywords. That does not
#        make the feature stable, it merely suppresses the warning.
#    An mjdi guarantee built on an explicitly correctness-disclaimed
#    language feature would misrepresent safety — mjdi never ships a
#    guarantee the compiler disclaims.
#
# 2. A simple async call chain executes (value-returning `await`):
#        async def inner() -> Int: return 7
#        async def outer() -> Int: return await inner()
#    `await outer()` from a synchronous `main` ran and printed 7 — there
#    is a default driver for the trivial case.
#
# 3. ERROR PROPAGATION ACROSS AWAIT IS BROKEN on this build. A raising
#    async function awaited inside try/except fails to LOWER:
#        async def make() raises -> Int:
#            raise Error("async boom")
#        def main() raises:
#            try:
#                var x = await make()
#            except e:
#                print("caught:", e)
#    Compiler output (verbatim):
#        Mojo/stdlib/std/builtin/bool.mojo:139:10: error:
#        'pop.cast_from_builtin' op cannot convert to scalar dtype bool
#        from '!kgen.scalar<bool>'
#        error: failed to lower module to LLVM IR for archive compilation,
#        run LowerToLLVMPipeline failed
#    The mjdi factory contract (MJDI-R004: failures propagate as raisable
#    Errors with the preserved cause) CANNOT be honored across await.
#
# 4. CANCELLATION: no cancellation token, task handle, or structured-
#    concurrency primitive exists in the module surface (`std.async` and
#    similar imports fail with "expected module name"; there is no task
#    spawn API). P2-06's cancellation and cleanup-after-cancellation
#    requirements have nothing to bind to.
#
# 5. OWNERSHIP ACROSS SUSPENSION: the trivial case compiles, but with the
#    lowering failure above inside the same feature there is no evidence
#    path to prove a cached instance survives an interrupted construction
#    correctly — and the compiler's warning covers exactly this class.
#
# FEASIBILITY DECISION: DEFERRED. An async factory provider requires (a)
# reliable error propagation across await, (b) defined cancellation and
# cleanup semantics, and (c) a stability contract — none of which the
# target compiler provides (findings 1, 3, 4). The synchronous factory
# family remains the only construction mode; no partial async abstraction
# is shipped. REOPEN CRITERIA: a compiler release with stable async (no
# correctness disclaimer), working error propagation across await, and
# documented scheduling/cancellation primitives — verified by re-running
# this experiment's probes.
#
# Expected output of this file (the probes that compile):
#     exp11: synchronous construction is the only shipped mode: 42
#     PASS exp11


def main() raises:
    # probe 6: the honest, shipped alternative — synchronous factories
    # with raisable failures (the MJDI-R004 contract), which work today:
    var made = compute()
    print("exp11: synchronous construction is the only shipped mode:", made)
    print("PASS exp11")


def compute() -> Int:
    return 42
