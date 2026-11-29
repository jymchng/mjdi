# ===----------------------------------------------------------------------=== #
# Example 04: alias bindings and lifetime inheritance.
# ===----------------------------------------------------------------------=== #
# Alias example: `register_alias[From, To]()` binds the requested type to
# the lifetime configuration of the target's provider. Resolving `From`
# constructs `From` through its own contract but caches it with the scope
# that `To` resolves to (here: singleton).
#

from .app import AppConfig, SqlUserRepository, UserRepository, run_demo
