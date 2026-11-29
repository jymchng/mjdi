# EXPECTED RUNTIME ABORT: reading an Inject marker that was never resolved.
# Services must be constructed through the container; direct construction
# leaves Inject fields unresolved and value() aborts with a diagnostic.
from mjdi import Injectable, Inject

struct Dep:
    def __init__(out self):
        pass

struct DirectService(Injectable):
    var dep: Inject[Dep]

    def __init__(out self):
        self.dep = Inject[Dep]()

def main():
    var direct = DirectService()
    print("is_resolved:", direct.dep.is_resolved())
    var _ = direct.dep.value()
