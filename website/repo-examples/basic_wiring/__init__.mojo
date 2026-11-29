# ===----------------------------------------------------------------------=== #
# Example 01: basic automatic wiring.
# ===----------------------------------------------------------------------=== #
# Minimal mjdi application: declare services, register them at compile
# time, resolve the entry-point service, and let mjdi wire the whole chain
# automatically.
#

from .app import GreetingService, MessageRenderer, run_demo
