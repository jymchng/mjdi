# A struct that declares InjectableLifecycle but implements only
# post_construct must be rejected: both lifecycle hooks are required and
# the trait provides no default implementations.
from mjdi import Injectable, InjectableLifecycle


struct Incomplete(Injectable, InjectableLifecycle):
    def __init__(out self):
        pass

    def post_construct(mut self) raises:
        pass


def main():
    var _ = Incomplete()
