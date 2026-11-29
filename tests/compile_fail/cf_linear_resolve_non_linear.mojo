# Compile-fail: the visitor overload of resolve is selected only for
# LinearService conformers — its trait bound rejects non-linear types, so
# the compiler rejects the call outright (overload resolution failure).
# Expected diagnostic: mentions the unsatisfied LinearService bound or the
# failed overload resolution.
from mjdi import Container, Registry


struct Plain:
    def __init__(out self):
        pass


def visit(p: Plain) raises:
    print("visited plain")


def main() raises:
    comptime reg = Registry().register[Plain]()
    var app = Container[type_of(reg)]()
    app.resolve[Plain](visit)
