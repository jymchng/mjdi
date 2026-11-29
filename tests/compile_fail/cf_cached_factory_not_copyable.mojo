# Compile-fail fixture: a cached (singleton) factory registration requires
# the product type to be Copyable, because consumers receive copies of the
# canonical product (Mojo value semantics).
from mjdi import Container, Registry
from mjdi.provider import provider_scope


struct Blob:
    """NOT Copyable, so it cannot be a cached factory product."""
    var payload: Int

    def __init__(out self):
        self.payload = 0


def make_blob() raises -> Blob:
    var blob = Blob()
    return blob^


def main() raises:
    comptime reg = Registry().use_provider[Blob, make_blob, provider_scope.singleton]()
    var app = Container[type_of(reg)]()
    print(app.resolve[Blob]().payload)
