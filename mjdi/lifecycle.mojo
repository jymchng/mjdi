# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# `InjectableLifecycle` — construction and release hooks for injectables.
#
# Conforming a struct to `InjectableLifecycle` (alongside `Injectable`) opts
# it into mjdi's lifecycle protocol: the container invokes `post_construct`
# once the instance is fully constructed and wired, and `pre_destruct`
# immediately before it releases a cached instance the container owns.
#
#     struct Inventory(Injectable, InjectableLifecycle):
#         var store: Inject[StoreConfig]
#         var cache: Cache
#
#         def __init__(out self):
#             self.store = Inject[StoreConfig]()
#             self.cache = Cache.empty()
#
#         def post_construct(mut self) raises:
#             # Every Inject field is resolved by now; reading one here is
#             # the documented way to prove the wiring phase finished.
#             self.cache = Cache.warm(self.store.value().items)
#
#         def pre_destruct(mut self):
#             self.cache.flush()
#
# Invocation points (the complete list — nothing else calls the hooks):
#
# - `post_construct` runs inside the default `Injectable.create`, after the
#   `Inject` fields are populated and before the instance is returned or
#   cached. It therefore fires on every transient resolution and once per
#   canonical construction of singleton/scoped providers (and once per
#   canonical alias-resolved construction, which goes through the same
#   `create` path). An error raised here propagates out of `resolve` and the
#   half-built instance is discarded — nothing is cached.
# - `pre_destruct` runs when mjdi releases a cached canonical instance
#   through an explicit release call: `Scope.close_scope()` for everything
#   cached in that scope, `Container.close()` for the container's cached
#   singleton (and cached factory/alias) instances. The hook fires before
#   the slot drops the value, so the instance is fully usable inside it.
#
# Deliberate exclusions:
#
# - Transient instances are returned by value and owned by the caller; their
#   release is ordinary Mojo deinitialization, which mjdi does not observe.
# - Consumer copies of singleton/scoped canonical instances are ordinary
#   values; only the canonical instance mjdi caches receives the hooks.
# - Value-provider slots hold application configuration, not lifecycle
#   state, and are exempt from `pre_destruct` (they also survive
#   `close_scope()` by design).
# - Linear services have their own release contract
#   (`LinearService.destroy(deinit self)`, invoked by the visitor overload
#   of `resolve`) and are not `Injectable` conformers at all.
# - Dropping a container or scope without `close()` / `close_scope()`
#   releases cached instances through Mojo's ordinary deinitialization
#   without lifecycle notification — call the explicit release method when
#   your services declare lifecycle hooks.
#
# `pre_destruct` is deliberately **non-raising**: it runs inside release
# paths (`close()` / `close_scope()` return `None`) where errors cannot be
# propagated. Keep release failures observable but non-fatal (log, set a
# status field); `post_construct` may raise, because construction happens in
# a raising context.
#


trait InjectableLifecycle:
    """The lifecycle contract for services mjdi constructs and caches.

    Both methods are **required** — the trait provides no defaults, so a
    struct that declares `InjectableLifecycle` without implementing either
    hook does not compile. Conform alongside `Injectable`
    (`struct Inventory(Injectable, InjectableLifecycle)`); mjdi then calls
    the hooks at exactly the points documented in the module docstring.
    """

    def post_construct(mut self) raises:
        """Invoked once the instance is fully constructed and wired.

        Runs inside the default `Injectable.create` after every `Inject`
        field has been populated — reading a resolved marker here is safe,
        and reading one is the clearest way to document that the hook runs
        post-wiring. The instance is handed to the hook mutably (an owned,
        never-yet-shared value), so the hook can initialize derived state —
        warm a cache, open a pool handle. May raise: the error propagates
        out of `resolve` and the half-built instance is discarded.
        """
        ...

    def pre_destruct(mut self):
        """Invoked immediately before mjdi releases a cached instance.

        Runs inside `Scope.close_scope()` and `Container.close()` for every
        cached canonical instance whose type declares the hook (class,
        factory, and alias providers). The instance is handed to the hook
        mutably and is fully usable — flush buffered state, close handles —
        and the release (slot drop) happens right after the hook returns.
        Must not raise — the release paths cannot propagate errors.
        """
        ...
