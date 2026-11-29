# Migration guide template (structure for future releases)

Every mjdi release that changes behavior, contracts, or diagnostics
ships a `docs/migration-<from>-to-<to>.md` guide built on this
structure. The rule that keeps the guides trustworthy is stated in the
0.7→0.8 guide and repeated here: **do not invent migration changes** —
every claim must be backed by the release itself (changelog entry,
compile-fail fixture, or suite evidence), and anything the release did
not change must be said so explicitly.

Write the guide at release time, from the release's own evidence:

1. **Header** — release pair, release date, pinned compiler version.
2. **The short version** — the honest headline: additive, or the list
   of must-change items. State first whether unmodified 0.7.x-style
   code compiles, and the verification command that proves it.
3. **New capabilities you can adopt incrementally** — before/after
   pairs (0.7.x pattern vs the new spelling), each tagged `mojo snippet`
   unless genuinely standalone. Opt-in only; nothing here is required.
4. **Changed contracts** — anything an implementer of mjdi's internal
   traits must update (parameters added to `ProviderSpec.validate_with`,
   methods joining `RuntimeChain`/`ProviderChain`, new `ProviderContext`
   hooks). Application code that only registers and resolves is
   unaffected — say so.
5. **Behavior changes to be aware of** — new defaults (guards on by
   default), diagnostics changes (IDs embedded in messages), and newly
   compile-enforced rules. For each: what changed, why, the code path
   that observes it, and the opt-out if one exists.
6. **Ownership and lifetime semantics** — either "no rule changed" or
   the precise delta. Ownership changes are never silent; link the
   experiment or fixture that pins the new behavior.
7. **Diagnostics changes** — new IDs (with catalog links), retired IDs
   (never renumbered — `diagnostics/catalog.json` records them), message
   text changes that break exact-match tooling.
8. **Compiler compatibility** — the pinned toolchain and whether the
   verified tier moved; link `compiler-compatibility.md`.
9. **Upgrade verification checklist** — numbered, mechanical steps a
   user runs to confirm the migration (rebuild, run tests, update
   message matchers, audit with `traced=True` / `graph_diff.py`), ending
   with the release's own suite/coverage evidence.
10. **See also** — changelog entry, related capability pages, templates.

Mechanical-replacement guidance (requirement 6 of the mission): when a
change has a mechanical rewrite (a renamed call, a moved import, a new
default parameter), give the exact before/after pair; when it does not,
say what judgment the user must apply instead of pretending a rewrite
exists.

House style: block tags per the documentation quality gate
(`mojo` / `mojo snippet` / `mojo pseudocode` / `text` — see
[Testing → Documentation quality gate](testing.md#documentation-quality-gate-p2-15)),
links resolved and gate-checked, historical figures quoted only as
historical.
