# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# `DependencyResolver` — the public resolution contract.
#
# The trait itself is declared in `provider.mojo` (so provider descriptors can
# reference it without an import cycle); this module is its public home.
#

from .provider import DependencyResolver
