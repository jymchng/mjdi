# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Lexical guards for scopes and containers (P1-13 / P1-14).
#
# Mojo has no `with` statement, but it has something just as strong: structs
# with a `__deinit__` destructor that the compiler is REQUIRED to run when
# the value goes out of scope — including when an error propagates through
# the frame (verified on the target compiler by `tests/test_guards.mojo`).
# That is RAII, and RAII is the safe lexical-scope-management pattern this
# module provides:
#
# - `with_scope(container, body)` — creates a scope, runs `body` with it,
#   guarantees `close_scope()` on normal completion AND on every error
#   path, and forwards the body's result. The body is a thin
#   (capture-free) function taking the scope by mutable reference and
#   returning a `Movable` value — return `String("")` when there is
#   nothing to report.
# - `with_container(container, body)` — the same contract for
#   `Container.close()`.
# - `ScopeGuard` / `ContainerGuard` — manual-ownership variants for code
#   that cannot use a function-style body: move the resource in, use it
#   through the guard's delegating methods, and `close()` runs exactly once
#   — explicitly, or automatically in `__deinit__` (which fires on error
#   unwinding too).
#
# Both guards are idempotent (`close()` is exactly-once) and use-after-close
# is prevented by ownership: the guard owns the resource, and once the guard
# itself is gone the resource is gone with it — the compiler rejects any
# further use.
#

from .container import Container, Scope
from .registry import ProviderChain, RuntimeChain


# ===----------------------------------------------------------------------=== #
# Function-style guards
# ===----------------------------------------------------------------------=== #


def with_scope[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    R: Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    body: def(mut Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking]) raises thin -> R,
) raises -> R:
    """Runs `body` with a freshly created scope, closing it exactly once.

    `container.create_scope()` produces the scope (with the container's
    configured values mirrored into it); `body` receives it by mutable
    reference and returns a `Movable` result, which `with_scope` forwards.
    `close_scope()` is guaranteed on normal completion and on every error
    path: an error raised by `body` is re-raised after the scope has been
    closed, so cached scoped instances (and their `pre_destruct` hooks)
    never leak past the statement.

    This is the recommended scope discipline (P1-13): the lexical structure
    of the call makes forgetting `close_scope()` impossible.
    """
    var scope = container.create_scope()
    return _scope_body_runner[registry, traced, collect_stats, reentrancy_guard, debug_tracking, R](scope^, body)


@inline(.always)
def _scope_body_runner[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool,
    collect_stats: Bool,
    reentrancy_guard: Bool,
    debug_tracking: Bool,
    R: Movable & Deinitable,
](
    var scope: Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    body: def(mut Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking]) raises thin -> R,
) raises -> R:
    """Runs `body` against `scope`, closing the scope on both exit paths."""
    try:
        var result = body(scope)
        scope.close_scope()
        return result^
    except e:
        scope.close_scope()
        raise e


def with_container[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    R: Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    body: def(mut Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking]) raises thin -> R,
) raises -> R:
    """Runs `body` with the container, closing it exactly once (P1-14).

    Configure values and resolve services inside `body` (return a `Movable`
    result, forwarded to the caller); `close()` is guaranteed on normal
    completion and on every error path (errors re-propagate after the
    close), so cached canonical instances (and their `pre_destruct` hooks)
    are always released by the statement.
    """
    return _container_body_runner[registry, traced, collect_stats, reentrancy_guard, debug_tracking, R](
        container, body
    )


@inline(.always)
def _container_body_runner[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool,
    collect_stats: Bool,
    reentrancy_guard: Bool,
    debug_tracking: Bool,
    R: Movable & Deinitable,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    body: def(mut Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking]) raises thin -> R,
) raises -> R:
    """Runs `body` against `container`, closing it on both exit paths."""
    try:
        var result = body(container)
        container.close()
        return result^
    except e:
        container.close()
        raise e


# ===----------------------------------------------------------------------=== #
# Ownership guards (manual lexical scoping)
# ===----------------------------------------------------------------------=== #


struct ScopeGuard[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](Defaultable, Deinitable):
    """Owns a `Scope` and closes it exactly once (P1-13).

    Move a scope in (`ScopeGuard(scope^)`); resolve through the guard;
    the scope closes when the guard closes. Explicit `close()` is
    exactly-once; if you never call it, `__deinit__` closes it when the
    guard leaves its lexical scope — on the normal path AND while an error
    is propagating (Mojo runs destructors during unwinding; verified by
    `tests/test_guards.mojo`).

    The guard is not `Movable` on purpose: moving a resource-owning guard
    would widen the lexical region in which the resource is alive.
    """

    var _scope: Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]
    var _closed: Bool

    def __init__(out self, var scope: Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]) raises:
        self._scope = scope^
        self._closed = False

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        """Resolves `T` through the guarded scope (scoped lifetimes work)."""
        return self._scope.resolve[T]()

    def set_value[T: Movable & Deinitable](mut self, var value: T) raises:
        """Supplies the runtime value for the value provider of `T`."""
        self._scope.set_value[T](value^)

    def has_value[T: Movable & Deinitable](self) -> Bool:
        """True when a value has been supplied for `T` in this scope."""
        return self._scope.has_value[T]()

    def is_closed(self) -> Bool:
        """True once the guarded scope has been closed."""
        return self._closed

    def close(mut self) -> None:
        """Closes the guarded scope exactly once (idempotent)."""
        if self._closed:
            return
        self._closed = True
        self._scope.close_scope()

    def __deinit__(deinit self):
        # Lexical-scope cleanup: runs on normal scope exit and while an
        # error is propagating through the owning frame.
        if not self._closed:
            self._closed = True
            self._scope.close_scope()


struct ContainerGuard[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](Defaultable, Deinitable):
    """Owns a `Container` and closes it exactly once (P1-14).

    Move a configured container in (`ContainerGuard(app^)`); resolve
    through the guard; the container closes when the guard closes.
    Explicit `close()` is exactly-once; `__deinit__` closes it if you never
    called it, on the normal path AND during error unwinding.

    The guard is not `Movable` on purpose (same rationale as `ScopeGuard`).
    """

    var _container: Container[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]
    var _closed: Bool

    def __init__(
        out self,
        var container: Container[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking],
    ) raises:
        self._container = container^
        self._closed = False

    def resolve[T: Movable & Deinitable](mut self) raises -> T:
        """Resolves `T` through the guarded container."""
        return self._container.resolve[T]()

    def set_value[T: Movable & Deinitable](mut self, var value: T) raises:
        """Supplies the runtime value for the value provider of `T`."""
        self._container.set_value[T](value^)

    def has_value[T: Movable & Deinitable](self) -> Bool:
        """True when a value has been supplied for `T`."""
        return self._container.has_value[T]()

    def create_scope(mut self) raises -> Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]:
        """Opens a scope from the guarded container (the container's own
        value slots are mirrored into it)."""
        return self._container.create_scope()

    def with_scope[
        R: Movable & Deinitable,
    ](
        mut self,
        body: def(mut Scope[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking]) raises thin -> R,
    ) raises -> R:
        """The guard-level spelling of `with_scope` (same guarantees)."""
        var scope = self._container.create_scope()
        return _scope_body_runner[Self.registry, Self.traced, Self.collect_stats, Self.reentrancy_guard, Self.debug_tracking, R](scope^, body)

    def is_closed(self) -> Bool:
        """True once the guarded container has been closed."""
        return self._closed

    def close(mut self) -> None:
        """Closes the guarded container exactly once (idempotent)."""
        if self._closed:
            return
        self._closed = True
        self._container.close()

    def __deinit__(deinit self):
        # Lexical-scope cleanup: runs on normal scope exit and while an
        # error is propagating through the owning frame.
        if not self._closed:
            self._closed = True
            self._container.close()
