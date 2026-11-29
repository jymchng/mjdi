# Named scopes and child scopes (P2-10)

Scopes gained **names** (diagnostics/tracing metadata) and a
**parent/child relationship** with a precise ownership model: the child
*copy-inherits* the parent's caches and then owns its state outright —
nothing is borrowed, so no child can outlive a borrowed parent resource.

## Named scopes

```mojo snippet
var scope = app.create_scope("request-1")
scope.scope_name()          # "request-1"
var unnamed = app.create_scope()
unnamed.scope_name()        # "" (no name)
```

Names appear in scope-create trace events (`traced=True` containers) and
let operators correlate scope lifetimes with units of work. They are
metadata only — resolution never looks at the name.

## Child scopes

```mojo snippet
var scope = app.create_scope("request-1")
var scope_counter = scope.resolve[Counter]()   # parent resolves its singleton
var child = scope.child_scope()
var child_counter = child.resolve[Counter]()   # copy-inherited: same tag
var child_worker = child.resolve[ScopedWorker]()  # child-local, the child's own cache
```

The **ownership lattice** (every row test-pinned by
`tests/test_child_scopes.mojo`):

| Rule | Behavior |
|------|----------|
| Copy-inheritance | A child starts from the parent's already-resolved cached instances as **copies**; the parent's canonical instances are untouched. |
| Child-local resolutions | New resolutions in the child cache in the **child's own cache** (per-context singleton semantics are unchanged). |
| Parent closure | Closing the parent never touches the child's copies — the child owns every copy outright. Resolutions in the child after the parent's close succeed. |
| Child closure | Closing the child releases exactly the child's cache (its inherited copies and its own resolutions); the parent is unaffected. |
| No promotion | Nothing the child resolves "leaks up" into the parent or outlives the child. There is no lifetime promotion in either direction. |
| One parent | A child is created from a scope (`scope.child_scope()`); scopes are one level deep relative to the container (`Container.create_scope` opens a root scope — there is no `Container`-level nesting of scopes into scopes of scopes beyond `child_scope`). |

## Why copies, not borrows

The child does not *borrow* the parent's cached instances: Mojo value
semantics make handing out references impossible (see
`docs/ownership-and-memory.md`), and a borrowed parent instance could
dangle after the parent closes — the exact leak the P2-10 requirements
forbid. Copy-inheritance gives the child a consistent, independently
owned view at creation time; everything it resolves afterwards is
child-local. The cost is one copy per inherited cached instance at
`child_scope()` time.

## Deterministic cleanup

`child.close_scope()` releases the child's cached instances in reverse
registration order with `pre_destruct` hooks — the same release walk as
any owner (see `docs/close-semantics.md`). The parent/child close pair is
independent: either order is valid, and both are pinned by the test file.

## Interaction with the P0 contracts

- **Value slots**: a child sees the parent's value-slot snapshot at
  creation time (copy-inherited); later parent `set_value` calls do not
  affect an existing child — the same mirroring rule as ordinary scopes
  (`docs/scope-behavior-matrix.md`).
- **Multi-bindings**: `resolve_all` in a child answers from the child's
  caches.
- **Debug tracking**: a `debug_tracking=True` parent produces tracked
  children; the D002 destructor diagnostic applies to each tracked owner's
  own unclosed cache.

## Tests

`tests/test_child_scopes.mojo` pins naming, copy-inheritance,
child-local resolution, parent/child close independence, and the
no-promotion rule. The runner-gated example is
`examples/scope_hierarchy/`.
