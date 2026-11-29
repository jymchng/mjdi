# ===----------------------------------------------------------------------=== #
# Example 06: request-scoped lifetimes with create_scope().
# ===----------------------------------------------------------------------=== #
# Scoped example: `provider_scope.scoped` services are cached per logical
# scope (one unit of work), obtained with `container.create_scope()`. Scoped
# providers cannot be resolved directly from the container.
#

from .app import RequestContext, RequestId, SessionHandler, run_demo
