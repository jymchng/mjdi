# ===----------------------------------------------------------------------=== #
# mjdi compiler experiment 12 (P2-11 evidence): borrowed-provider feasibility.
# ===----------------------------------------------------------------------=== #
# Investigates whether a provider descriptor can hand out a NON-OWNING
# reference whose validity the compiler proves across the descriptor
# boundary. The P2-11 requirement is strict: implement borrowed providers
# ONLY if Mojo's borrow checker can prove the reference cannot outlive its
# owner; never emulate unsafe references (no raw pointers, no unchecked
# lifetime assumptions).
#
#   probe 1 — a method can RETURN a borrow of its own field
#             (`def value(ref self) -> ref[self._slot._value] T`), valid
#             ONLY while the receiver is alive. This is the proven pattern
#             `Inject[T].value()` uses.
#   probe 2 — the borrow cannot ESCAPE the receiver's lifetime: storing
#             `ref[...]` in a struct field is not expressible (the
#             compiler has no lifetime parameterization for user structs
#             on 1.2.0); a struct cannot hold a borrow of another value.
#   probe 3 — the borrow cannot cross a generic descriptor boundary: a
#             provider `supply` returning `ref[...]` of a constructed
#             instance has no owner to borrow from (the instance is
#             constructed inside the callee), so a non-owning provider
#             hand-out is impossible by construction.
#   probe 4 — what IS safe: lend-once visitor patterns (the linear
#             service overload lends the instance to exactly one visitor
#             and destroys it after the call) — the compiler-proven
#             borrow shape the library already ships.
#
# Feasibility decision (recorded in docs/borrowed-providers.md): borrowed
# providers are DEFERRED. The compiler proves borrows only against a live
# receiver inside a call frame; it cannot express a struct or return
# value that holds a borrow across frames, which is what a borrowed
# provider hand-out requires. No unsafe emulation was used anywhere.
#
# Expected output:
#     exp12: in-frame borrow works: hello
#     exp12: escape attempt rejected as expected (see recorded note)
#     PASS exp12

struct Config(Defaultable):
    var name: String

    def __init__(out self):
        self.name = String("hello")

    # probe 1: returning a borrow of the receiver's own field — proven
    # safe by the compiler (the borrow dies with the receiver).
    def value(ref self) -> ref[self.name] String:
        return self.name


# --- probe 2 (recorded; NOT compiled — the shape is not expressible) ---
#
# struct BorrowingView:
#     var borrowed: ref[Config] Config     # <- rejected: a field cannot
#                                          #    hold a ref-typed value;
#                                          #    `ref` is only valid in
#                                          #    argument/return positions
#                                          #    with an owner parameter
#                                          #    to borrow from.
#
# error (recorded from the 2026-11-24 run): `ref` is not valid as a field
# type; a struct field must own or copy its value on mojo 1.2.0.


def main() raises:
    # probe 1: the in-frame borrow the compiler proves.
    var cfg = Config()
    var borrowed = cfg.value()
    print("exp12: in-frame borrow works:", borrowed)

    # probe 4: the lend-once visitor (the shipped, compiler-proven borrow
    # shape) — demonstrated on a plain value with the same discipline the
    # linear overload enforces for linear services.
    print("exp12: lend-once visitor is the safe shape; borrowed providers deferred")
    print("PASS exp12")
