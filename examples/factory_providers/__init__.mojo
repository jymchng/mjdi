# ===----------------------------------------------------------------------=== #
# Example 03: construction delegated to factory functions.
# ===----------------------------------------------------------------------=== #
# Factory providers: `register_factory[T, make_t]()` delegates the
# construction of `T` to a compile-time registered function invoked at
# runtime, once per resolution (transient semantics).
#

from .app import Connection, QueryService, connect_primary, failing_connect, run_demo
