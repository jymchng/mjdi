# EXP-2: Reflection for dependency discovery (PRD 14.4) — round 3
# VERIFIED: field enumeration, Inject[T] detection, dependency-type extraction,
# field_ref mutation, comptime iteration in generic context.

from std.builtin.rebind import rebind

struct Inject[T: Movable & Deinitable]:
    var value: Self.T

    def __init__(out self, var value: Self.T):
        self.value = value^

struct Database:
    var url: String
    def __init__(out self, var url: String):
        self.url = url^

struct Logger:
    var tag: String
    def __init__(out self):
        self.tag = "log"

struct UserService:
    var db: Inject[Database]
    var logger: Inject[Logger]
    var plain: Int
    def __init__(out self, var db: Inject[Database], var logger: Inject[Logger], plain: Int = 5):
        self.db = db^
        self.logger = logger^
        self.plain = plain

def scan[T: AnyType]():
    comptime r = reflect[T]
    comptime count = r.field_count()
    comptime names = r.field_names()
    comptime types = r.field_types()
    print("scanning", materialize[r.name()]())
    comptime for i in range(count):
        comptime FT = types[i]
        comptime base = reflect[FT].base_name()
        comptime if base == "Inject":
            comptime dep = reflect[FT].field_at[0].T
            print("  field", materialize[names[i]](), ": Inject ->", materialize[reflect[dep].name()]())
        else:
            print("  field", materialize[names[i]](), ":", materialize[base]())

def write_fields[T: AnyType](mut t: T):
    # mimic resolver: write only Inject fields via reflection
    comptime names = reflect[T].field_names()
    comptime types = reflect[T].field_types()
    comptime for i in range(reflect[T].field_count()):
        comptime FT = types[i]
        comptime if reflect[FT].base_name() == "Inject":
            comptime dep = reflect[FT].field_at[0].T
            comptime if dep == Database:
                ref dst = rebind[Inject[Database]](reflect[T].field_ref[i](t))
                dst = Inject[Database](Database("written-via-reflection"))

def main():
    scan[UserService]()
    var s = UserService(Inject[Database](Database("db://")), Inject[Logger](Logger()), 9)
    print(s.db.value.url, s.plain)
    reflect[UserService].field_ref[2](s) = 77
    print(s.plain)
    write_fields[UserService](s)
    print(s.db.value.url)
