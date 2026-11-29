# EXP-3 round 3: linked-list registry with trait-polymorphic lookup
# Verifies:
#   R1. registry chaining
#   R2. trait static methods called on GENERIC type params (R.has[T]())
#   R3. trait instance methods called on GENERIC-typed fields (self.rest.get[T]())
#   R4. recursive runtime storage mirroring registry shape
#   R5. comptime recursion with early exit + duplicate detection

trait Spec:
    @staticmethod
    def provides[T: AnyType]() -> Bool:
        return False

trait RegistryLike:
    @staticmethod
    def has[T: AnyType]() -> Bool:
        return False

struct ClassProvider[T: AnyType](Spec, Defaultable):
    def __init__(out self):
        pass
    @staticmethod
    def provides[U: AnyType]() -> Bool:
        return U == Self.T

struct ValueProvider[T: AnyType](Spec, Defaultable):
    def __init__(out self):
        pass
    @staticmethod
    def provides[U: AnyType]() -> Bool:
        return U == Self.T

struct EmptyRegistry(RegistryLike, Defaultable):
    def __init__(out self):
        pass
    def register[P: Defaultable & Movable & Deinitable](self) -> Registry[P, Self]:
        return Registry[P, Self]()

struct Registry[H: Movable & Deinitable, Rest: Defaultable & Movable & Deinitable](RegistryLike, Defaultable):
    def __init__(out self):
        pass
    def register[P: Defaultable & Movable & Deinitable](self) -> Registry[P, Self]:
        return Registry[P, Self]()
    @staticmethod
    def has[T: AnyType]() -> Bool:
        comptime if conforms_to(Self.H, Spec):
            if Self.H.provides[T]():
                return True
        # delegate to tail via trait-static dispatch on generic type
        comptime if conforms_to(Self.Rest, RegistryLike):
            return generic_has[T, Self.Rest]()
        return False

def generic_has[T: AnyType, R: RegistryLike]() -> Bool:
    return R.has[T]()

# ---- runtime storage ----
trait StoreLike:
    def get_has[T: AnyType](self) -> Bool:
        return False

struct EmptyStore(StoreLike, Defaultable):
    def __init__(out self):
        pass

struct SingletonStore[H: Movable & Deinitable, Rest: StoreLike & Defaultable & Movable & Deinitable](StoreLike, Defaultable):
    var value: Optional[Self.H]
    var rest: Self.Rest
    def __init__(out self):
        self.value = Optional[Self.H](None)
        self.rest = Self.Rest()
    def get_has[T: AnyType](self) -> Bool:
        comptime if conforms_to(Self.H, Spec):
            if Self.H.provides[T]():
                return self.value is not None
        return self.rest.get_has[T]()

def main():
    comptime reg = EmptyRegistry().register[ClassProvider[ServiceA]]().register[ValueProvider[ServiceB]]()
    print("A registered:", generic_has[ServiceA, type_of(reg)]())
    print("B registered:", generic_has[ServiceB, type_of(reg)]())
    print("C registered:", generic_has[ServiceC, type_of(reg)]())
    var store = SingletonStore[ClassProvider[ServiceA], SingletonStore[ValueProvider[ServiceB], EmptyStore]]()
    print("store A set:", store.get_has[ServiceA]())
    print("store B set:", store.get_has[ServiceB]())
    print("store C set:", store.get_has[ServiceC]())

struct ServiceA:
    def __init__(out self):
        pass

struct ServiceB:
    def __init__(out self):
        pass

struct ServiceC:
    def __init__(out self):
        pass
