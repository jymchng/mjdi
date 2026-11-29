# ===----------------------------------------------------------------------=== #
# mjdi examples: runnable mini-applications with per-example tests.
# ===----------------------------------------------------------------------=== #
# mjdi example applications.
#
# Each subdirectory is a small, self-contained application that demonstrates
# one mjdi capability end to end:
#
# - `app.mojo` declares the services, wires them with a compile-time registry,
#   and exposes `run_demo()` (deterministic report string) plus `main()`.
# - `tests/test_example_<name>.mojo` exercises every declared struct and
#   function of the example and asserts the golden `run_demo()` output.
#
# Run an example from the project root:
#
#     mojo run -I . examples/basic_wiring/app.mojo
#
# See `examples/README.md` for the catalog.
#
