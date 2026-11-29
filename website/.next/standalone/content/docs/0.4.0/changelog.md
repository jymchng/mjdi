# Changelog

The canonical changelog lives at the repository root:
[`CHANGELOG.md`](../CHANGELOG.md).

Current release: **0.4.0 — Third-party structures (2026-11-19)**:

- the `use_*` registration family (`use_value`, `use_provider`) for structs
  you do not own and cannot conform to `Injectable`;
- cached factory scopes — `register_factory` / `use_provider` accept
  `provider_scope.singleton` / `.scoped` to construct once per owning
  context and hand out copies (`T: Copyable` required, checked at
  registration);
- the third-party guide [`third-party.md`](third-party.md) plus updates
  across the documentation set;
- repository collaboration files (`CLAUDE.md`, `AGENTS.md`, `OWNERS.md`,
  root `CHANGELOG.md`, `skills/`, `llms.txt` / `llms-full.txt`) and the MIT
  `LICENSE`.

For the full history — 0.3.0 (documentation set), 0.2.0 (ten example
applications), and 0.1.0 (the initial library release) — see the root
changelog.
