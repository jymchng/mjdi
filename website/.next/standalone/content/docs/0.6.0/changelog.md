# Changelog

The canonical changelog lives at the repository root:
[`CHANGELOG.md`](../CHANGELOG.md).

Current release: **0.6.0 — Linear services (2026-11-19)**:

- linear-service support built on Mojo linear types: mark a struct with
  `@__annotations(mjdi_linear)` and conform it to `LinearService`, register
  it through the linear overload of `register[T]()` (selected by the
  `LinearService` trait bound against the regular overload's
  `where not conforms_to(T, LinearService)` clause), and consume it with
  the visitor overload `container.resolve[T](visitor)` — constructed in
  place, lent to exactly one visitor, destroyed explicitly right after the
  visitor returns. No new method names: trait bounds and where clauses
  discriminate the linear paths;
- new `mjdi/annotations.mojo` (the annotation query `is_linear[T]()` and the
  `mjdi_linear` literal) and `mjdi/linear.mojo` (the `LinearService`
  contract and the `LinearProvider` descriptor) modules, with the
  annotation-reflection surface verified by
  `experiments/exp7_annotations.mojo`;
- five new compile-fail fixtures (`cf_linear_*.mojo`) and the
  [`linear-services.md`](linear-services.md) guide; the test suite is now
  52 checks and library API-surface coverage is 261/261 (100%).

For the full history — 0.5.0 (documentation website and MCP endpoint),
0.4.0 (third-party structures and cached factory scopes), 0.3.0 (the
documentation set), 0.2.0 (ten example applications), and 0.1.0 (the
initial library release) — see the root changelog.
