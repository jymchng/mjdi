# EXP-6 (final): Trait evidence inside comptime branches — VERIFIED.
#
# Findings:
#   - `comptime if conforms_to(T, Trait):` grants method-call evidence on T
#   - equality-based evidence (`comptime if U == Concrete`) does NOT grant
#     conversion evidence, and type equality is unreliable inside functions
#     with multiple type parameters on the current compiler (see
#     docs/technical-investigation.md finding 30)
#   - `rebind_var[Dest](value)` converts in return position; assignment needs
#     `rebind_var[Optional[T]](Optional[U](v^))`
#   - comptime assert conditions evaluate reliably; comptime-if conditions
#     referencing the enclosing generic struct's `Self` can mis-evaluate
trait Buildable(Defaultable):
    @staticmethod
    def build() -> Self:
        return Self()

struct Thing(Buildable):
    var x: Int

    def __init__(out self):
        self.x = 3

def construct[T: Movable & Deinitable](out result: T):
    comptime if conforms_to(T, Buildable):
        result = T.build()
    else:
        comptime assert False, "type is not Buildable"

def main():
    var t = construct[Thing]()
    print("built:", t.x)
