# ===----------------------------------------------------------------------=== #
# Example 05: singleton lifetime across consumers.
# ===----------------------------------------------------------------------=== #
# Singleton example: `register[T, provider_scope.singleton]()` constructs
# one canonical instance per container; every consumer receives a copy of
# it. The construction-time snapshot proves the "constructed once" property.
#

from .app import AppConfig, AuditLog, BillingService, run_demo
