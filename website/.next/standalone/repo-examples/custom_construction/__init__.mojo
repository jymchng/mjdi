# ===----------------------------------------------------------------------=== #
# Example 07: custom construction via an Injectable.create override.
# ===----------------------------------------------------------------------=== #
# Custom construction: a struct overrides the static `create` method of
# the `Injectable` trait to take full control of how its instances are
# built, while still receiving its dependencies from the resolver.
#

from .app import HttpGateway, RetryConfig, run_demo
