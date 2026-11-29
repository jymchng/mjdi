# EXP-4 (final): Two-phase reflective construction — VERIFIED against Mojo 1.2.0.
#
# Findings:
#   - reflective arbitrary-argument construction is not expressible safely:
#       * splatting a Tuple into a fixed-arity callee is rejected
#       * pack/tuple concatenation at call sites is rejected
#       * passing `T.__init__` as a function value is rejected
#       * `field_ref` on an uninitialized `out` parameter is rejected
#   - the safe contract: default-construct T, then write Inject fields via
#     `reflect[T].field_ref[i]` with `rebind` on the destination ref
#   - `comptime if` pruning is mandatory: a runtime `if` over a comptime
#     condition instantiates BOTH branches and crashes on non-struct fields
from std.builtin.rebind import rebind
from std.reflection import reflect

# Minimal marker for the experiment: stores the dependency directly, so the
# experiment can unwrap it with a single field_at[0].T hop. (The library's
# production Inject stores Optional[T] and uses the marker-trait dispatch
# instead of type unwrapping; see mjdi/inject.mojo.)
struct Inject[T: Defaultable & Movable & Deinitable](Defaultable):
    var value: Self.T

    def __init__(out self):
        self.value = Self.T()

    def __init__(out self, var value: Self.T):
        self.value = value^

struct Database(Defaultable):
    var url: String

    def __init__(out self):
        self.url = "default"

    def __init__(out self, var url: String):
        self.url = url^

struct Logger(Defaultable):
    def __init__(out self):
        pass

    def __init__(out self, *, copy: Self):
        pass

struct UserService(Defaultable):
    var db: Inject[Database]
    var logger: Inject[Logger]

    def __init__(out self):
        self.db = Inject[Database]()
        self.logger = Inject[Logger]()

def resolve_database() -> Database:
    return Database("db://resolved")

def resolve_logger() -> Logger:
    return Logger()

def construct[T: Defaultable & Movable](var ctx: Int) -> T:
    """Two-phase construction: default-init, then populate Inject fields."""
    var instance = T()
    comptime names = reflect[T].field_names()
    comptime types = reflect[T].field_types()
    comptime for i in range(reflect[T].field_count()):
        comptime FT = types[i]
        comptime if reflect[FT].base_name() == "Inject":
            comptime inner = reflect[FT].field_at[0].T
            comptime if inner == Database:
                ref dst = rebind[Inject[Database]](reflect[T].field_ref[i](instance))
                dst = Inject[Database](resolve_database())
            comptime if inner == Logger:
                ref dst = rebind[Inject[Logger]](reflect[T].field_ref[i](instance))
                dst = Inject[Logger](resolve_logger())
    return instance^

def main():
    var service = construct[UserService](1)
    print("db url:", service.db.value.url)
    print("logger ok")
