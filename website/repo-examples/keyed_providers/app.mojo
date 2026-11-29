# Keyed/qualified registrations (P2-01 / P2-02): two implementations of
# one abstraction selected by compile-time keys.

from mjdi import Container, Inject, Injectable, Keyed, Registry


struct PrimaryKey: pass
struct AnalyticsKey: pass


struct Database(Injectable, Copyable):
    var _tag: String

    def __init__(out self):
        self._tag = String("primary")

    def __init__(out self, tag: String):
        self._tag = tag

    def query(self) -> String:
        return self._tag + "-rows"


struct OrderService(Injectable):
    var db: Inject[Database, PrimaryKey]

    def __init__(out self):
        self.db = Inject[Database, PrimaryKey]()

    def place(self) -> String:
        return "order:" + self.db.value().query()


struct AnalyticsService(Injectable):
    var db: Inject[Database, AnalyticsKey]

    def __init__(out self):
        self.db = Inject[Database, AnalyticsKey]()

    def report(self) -> String:
        return "stats:" + self.db.value().query()


def make_primary() raises -> Database:
    return Database("primary")


def make_analytics() raises -> Database:
    return Database("analytics")


comptime app_registry = (
    Registry()
    .register_keyed_factory[Database, PrimaryKey, make_primary]()
    .register_keyed_factory[Database, AnalyticsKey, make_analytics]()
    .register[OrderService]()
    .register[AnalyticsService]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()
    var orders = app.resolve[OrderService]()
    var stats = app.resolve[AnalyticsService]()
    var out = orders.place() + " | " + stats.report()
    app.close()
    return out


def main() raises:
    print(run_demo())
