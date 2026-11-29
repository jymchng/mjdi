# ===----------------------------------------------------------------------=== #
# Example 10: the mixed-providers checkout application (capstone).
# ===----------------------------------------------------------------------=== #
# Capstone example: one application using every provider kind together —
# value, factory, class (singleton/transient/scoped), and custom
# construction — plus registration introspection over the registry type.
#

from .app import (
    CheckoutService,
    IdGenerator,
    Inventory,
    OrderRepository,
    ReceiptFormatter,
    StoreConfig,
    kind_label,
    run_demo,
    scope_label,
)
