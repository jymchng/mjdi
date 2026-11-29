# Crash-expected fixture: a scoped factory product must be resolved through
# a Scope; resolving it directly from the container raises the mjdi
# diagnostic at the point of resolution.
from mjdi import Container, Registry
from mjdi.provider import provider_scope


struct ExtSession(Copyable):
    """External per-unit-of-work object (a scoped factory product)."""
    var stamp: Int

    def __init__(out self, stamp: Int):
        self.stamp = stamp

    def __init__(out self, *, copy: Self):
        self.stamp = copy.stamp


def make_session() raises -> ExtSession:
    var session = ExtSession(1)
    return session^


def main() raises:
    comptime reg = Registry().use_provider[ExtSession, make_session, provider_scope.scoped]()
    var app = Container[type_of(reg)]()
    print(app.resolve[ExtSession]().stamp)
