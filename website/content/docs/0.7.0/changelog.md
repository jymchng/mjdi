# Changelog

The canonical changelog lives at the repository root:
[`CHANGELOG.md`](../CHANGELOG.md).

Current release: **0.7.0 — Injectable lifecycle hooks (2026-11-20)**:

- the `InjectableLifecycle` trait (`mjdi/lifecycle.mojo`) with two
  required hooks: `post_construct(mut self) raises` — invoked by the
  default `Injectable.create` after every `Inject` field is populated
  (every transient resolution; once per canonical singleton/scoped/alias
  construction), errors propagate and nothing is cached — and
  `pre_destruct(mut self)` — invoked immediately before mjdi releases a
  cached canonical instance, on the explicit release paths
  `Scope.close_scope()` and the new `Container.close()`;
- `Container.close()` as the container-level explicit release (mirroring
  `close_scope()`): cached singletons/alias/factory canonical instances
  are dropped and re-constructed on the next resolve; value slots
  survive;
- compile-time `conforms_to` gates in the class/factory/alias provider
  descriptors — no runtime cost for types that do not declare the hooks;
  value-provider slots are deliberately exempt (configuration, not
  lifecycle state);
- the new [`lifecycle.md`](lifecycle.md) guide, the
  `cf_lifecycle_missing_pre_destruct` compile-fail fixture, and
  `tests/test_lifecycle.mojo` (hook ordering, release and
  re-construction semantics, the factory-product exclusion, and exactly
  5 counted `pre-destruct:` markers); the test suite is now 55 checks and
  library API-surface coverage is 270/270 (100%).

For the full history — 0.6.0 (linear services via
`@__annotations(mjdi_linear)`), 0.5.0 (documentation website and MCP
endpoint), 0.4.0 (third-party structures and cached factory scopes),
0.3.0 (the documentation set), 0.2.0 (ten example applications), and
0.1.0 (the initial library release) — see the root changelog.
