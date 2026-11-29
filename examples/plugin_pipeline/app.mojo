# Multi-bindings + optional dependencies (P2-03 / P2-04): a plugin
# pipeline consuming every registered handler, with optional telemetry.

from mjdi import All, Container, Inject, Injectable, OptionalInject, Registry


struct Handler(Injectable, Copyable):
    var _name: String

    def __init__(out self):
        self._name = String("core")

    def __init__(out self, name: String):
        self._name = name

    def handle(self) -> String:
        return self._name


struct AuditKey: pass
struct MetricsKey: pass


struct Telemetry(Injectable, Copyable):
    def __init__(out self):
        pass

    def collect(self) -> String:
        return "tlm"


struct Pipeline(Injectable):
    var handlers: All[Handler]
    var telemetry: OptionalInject[Telemetry]

    def __init__(out self):
        self.handlers = All[Handler]()
        self.telemetry = OptionalInject[Telemetry]()

    def run(self) -> String:
        var out = String("")
        for handler in self.handlers.value():
            if out.byte_length() > 0:
                out += String("->")
            out += handler.handle()
        if self.telemetry.present():
            out += String("|") + self.telemetry.value().collect()
        return out


def make_audit() raises -> Handler:
    return Handler("audit")


def make_metrics() raises -> Handler:
    return Handler("metrics")


comptime app_registry = (
    Registry()
    .register[Handler]()
    .register_keyed_factory[Handler, AuditKey, make_audit]()
    .register_keyed_factory[Handler, MetricsKey, make_metrics]()
    .register[Pipeline]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()
    var pipeline = app.resolve[Pipeline]()
    var out = pipeline.run()
    app.close()
    return out


def main() raises:
    print(run_demo())
