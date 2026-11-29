# EXP-1 (final): Trait capabilities required by mjdi — VERIFIED against Mojo 1.2.0.
#
# Findings:
#   - trait methods without `self` must be `@staticmethod`
#   - `Self()` in a provided method requires the trait to inherit `Defaultable`
#   - generic trait methods (`[R: Trait]`) work with default implementations,
#     both as instance methods and as static methods
#   - conforming structs can override provided methods
#   - direct access of trait members (`Trait.method()`) is not supported
trait ResolverLike:
    def resolve_int(self) -> Int:
        return 7

struct IntResolver(ResolverLike):
    def __init__(out self):
        pass

# A: provided method constructing Self (requires Defaultable inheritance)
trait MakesSelf(Defaultable):
    @staticmethod
    def make() -> Self:
        return Self()

# B: generic static trait method with a trait-constrained parameter
trait MakesSelfGeneric(Defaultable):
    @staticmethod
    def make[R: ResolverLike](mut r: R) -> Self:
        _ = r.resolve_int()
        return Self()

# C: instance method with a generic parameter
trait GenericInstance:
    def handle[R: ResolverLike](self, r: R) -> Int:
        return r.resolve_int()

struct Widget(MakesSelf, MakesSelfGeneric, GenericInstance):
    var x: Int

    def __init__(out self):
        self.x = 1

    def handle[R: ResolverLike](self, r: R) -> Int:
        return r.resolve_int() * 10

def main():
    var w = Widget.make()
    print("make:", w.x)
    var r = IntResolver()
    var w2 = Widget.make[IntResolver](r)
    print("generic make:", w2.x)
    var w3 = Widget()
    print("generic instance (override):", w3.handle[IntResolver](r))
