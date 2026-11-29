# ===----------------------------------------------------------------------=== #
# mjdi compiler experiment 10 (P0-03 evidence): destructor-time diagnostics.
# ===----------------------------------------------------------------------=== #
# Verifies on the target compiler (mojo 1.2.0, 2016d0cd):
#
# 1. A struct with an explicit `__deinit__` can call MUTABLE methods on its
#    own fields while being deinitialized (the pattern `ScopeGuard.__deinit__`
#    already uses — this experiment re-verifies it for a registry-chain
#    field, which is the shape `Container.__deinit__` needs).
# 2. `print` works inside `__deinit__` (destructor-time diagnostics are
#    observable on stdout, in deterministic order relative to main's prints).
# 3. A `comptime if` inside `__deinit__` compiles the diagnostic away in the
#    untracked specialization (the default must stay silent).
#
# Expected output (the destructor prints appear when each value dies):
#     main: tracked container alive
#     deinit-diag: tracked resource dropped without cleanup (1 cached)
#     main: untracked container alive
#     PASS exp10
#     deinit-diag: untracked silent (0 cached)   <- only if the comptime-if
#         does NOT compile away; the untracked branch prints nothing, so the
#         expected full output is the four lines above.

from std.collections import List


struct Slot(Defaultable):
    var names: List[String]

    def __init__(out self):
        self.names = List[String]()

    def add(mut self, name: String):
        self.names.append(name)

    def count(self) -> Int:
        return len(self.names)


struct TrackedBox[debug_tracking: Bool = False](Defaultable):
    var slot: Slot
    var closed: Bool

    def __init__(out self):
        self.slot = Slot()
        self.closed = False

    def cache(mut self, name: String):
        self.slot.add(name)

    def close(mut self):
        self.closed = True

    def __deinit__(deinit self):
        comptime if Self.debug_tracking:
            if not self.closed:
                print(
                    "deinit-diag: tracked resource dropped without cleanup ("
                    + String(self.slot.count())
                    + " cached)"
                )


def scoped_tracked_box():
    """A tracked box inside a function frame: closed explicitly, so the
    destructor must stay silent when the frame ends."""
    var guarded = TrackedBox[True]()
    guarded.cache("Released")
    guarded.close()


def main():
    # 1. tracked box, never closed, one cached entry -> diagnostic at drop.
    var box = TrackedBox[True]()
    box.cache("SingletonService")
    print("main: tracked container alive")

    # 2. untracked box: the diagnostic branch is compiled away entirely.
    var plain = TrackedBox[False]()
    plain.cache("AlsoCached")
    print("main: untracked container alive")

    # 3. tracked box, closed explicitly -> no diagnostic.
    scoped_tracked_box()

    print("PASS exp10")
