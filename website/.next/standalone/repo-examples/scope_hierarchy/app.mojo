# Named and child scopes (P2-10): scope naming, copy-inheritance, and
# independent release.

from mjdi import Container, Injectable, Registry
from mjdi.provider import provider_scope


struct Session(Injectable, Copyable):
    var _label: String

    def __init__(out self):
        self._label = String("session")

    def __init__(out self, label: String):
        self._label = label

    def label(self) -> String:
        return self._label


struct Cache(Injectable, Copyable):
    def __init__(out self):
        pass

    def name(self) -> String:
        return "cache"


comptime app_registry = (
    Registry()
    .register[Session, provider_scope.scoped]()
    .register[Cache, provider_scope.singleton]()
)


def run_demo() raises -> String:
    var app = Container[type_of(app_registry)]()

    var request = app.create_scope("request-42")
    var scope_line = "scope:" + request.scope_name()

    var session = request.resolve[Session]()
    var session_line = "session:" + session.label()

    # A child scope inherits copies of what the parent resolved and
    # owns every copy outright: closing the parent never touches it.
    var child = request.child_scope()
    var child_session = child.resolve[Session]()
    var child_line = "child session:" + child_session.label()

    request.close_scope()
    var after_parent_close = child.resolve[Cache]()
    var after_line = "child resolves after parent close: " + after_parent_close.name()
    child.close_scope()

    app.close()
    return (
        scope_line
        + "\n"
        + session_line
        + "\n"
        + child_line
        + "\n"
        + after_line
    )


def main() raises:
    print(run_demo())
