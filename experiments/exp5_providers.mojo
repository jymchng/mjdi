# EXP-5 (final): Provider descriptor mechanics — VERIFIED against Mojo 1.2.0.
#
# Findings:
#   - enums are declared with `__enum` + `case` members in Mojo 1.2.0 and
#     have no __eq__; compare via `_get_enum_discriminant()`
#   - self-referential function-type parameters compile:
#     `factory: def() raises thin -> T`; invoke with `Self.factory()`
#   - `x.copy()` works for Copyable-conforming types
#   - enum parameters materialize with `materialize[...]()`
__enum provider_scope:
    case transient
    case singleton
    case scoped

def make_db() raises -> Int:
    return 42

struct FactoryProvider[T: Movable & Deinitable, factory: def() raises thin -> T]:
    def __init__(out self):
        pass

    @staticmethod
    def invoke() raises -> Self.T:
        return Self.factory()

struct Registry[H: Defaultable & Movable & Deinitable, scope: provider_scope, Rest: Defaultable & Movable & Deinitable]:
    var head: Self.H
    var rest: Self.Rest

    def __init__(out self):
        self.head = Self.H()
        self.rest = Self.Rest()

    @staticmethod
    def scope_of_head() -> provider_scope:
        return materialize[Self.scope]()

struct Empty(Defaultable):
    def __init__(out self):
        pass

def copyable_check[T: Copyable](x: T) -> T:
    return x.copy()

def main() raises:
    comptime is_singleton = Registry[Int, provider_scope.singleton, Empty].scope_of_head()._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant()
    print("singleton param readable:", is_singleton)
    var v = FactoryProvider[Int, make_db].invoke()
    print("factory invoked:", v)
    var c = copyable_check[Int](5)
    print("copy works:", c)
