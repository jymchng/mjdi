# ===----------------------------------------------------------------------=== #
# Example 08: a layered application wired across four levels.
# ===----------------------------------------------------------------------=== #
# Layered application example: controller -> service -> repository ->
# database gateway. mjdi resolves the whole chain transitively from the
# controller, mixing transient and singleton lifetimes.
#

from .app import AppConfig, HttpController, OrderRepository, OrderService, SqlGateway, Validator, run_demo
