# Security and supply-chain posture (P2-18)

The practical baseline for mjdi 0.10.0: what the attack surfaces are,
what is enforced, what is documented as opt-in, and how the release
chain is protected. Companion documents: [SECURITY.md](../SECURITY.md)
(reporting), [distribution.md](distribution.md) (install integrity).

## The threat surfaces

| Surface | Untrusted input? | Posture |
|---------|------------------|---------|
| Library (`mjdi/*.mojo`) | No network, no files, no env | Compile-time validation of the developer's own program; runtime diagnostics on misuse. Single-threaded per the documented contract. |
| Website (docs routes, playground) | Query params, request paths | All content from the repository itself; user input only selects what to display. |
| MCP endpoint (`/api/mcp`) | JSON-RPC requests | Read-only tools; zod-validated inputs; size limits; no session state; no code execution. |
| Release tooling | The repository tree only | Offline generation; checksums + SBOM; nothing downloaded or executed from artifacts. |

## Library

- **Zero third-party dependencies.** The library imports the Mojo
  standard library only — no supply chain beyond the pinned compiler.
- **No global state.** Mutable global/static state is forbidden by the
  architecture (documented in [architecture](architecture.md)); there is
  no shared hidden state to corrupt, and containers/scope instances are
  single-threaded per the documented concurrency contract, so the
  sanctioned multi-thread shape is one container per thread.
- **Compile-time rejection of misconfiguration.** Wrong wiring fails
  the build (33 compile-fail fixtures); runtime misuse aborts with
  stable-ID diagnostics rather than undefined behavior.

## Documentation website

- **Content provenance.** Every rendered page comes from `docs/` in the
  repository (latest) or a release-time snapshot
  (`website/content/docs/<version>/`) — no user-generated content exists
  anywhere on the site, and the website build regenerates pages from
  those files only.
- **Unsafe rendering.** One `dangerouslySetInnerHTML` exists, in the
  shared chart component (`website/src/components/ui/chart.tsx`); it
  injects a static theme `<style>` built from code constants, never
  from request data. Documentation markdown is rendered through React
  components; raw HTML in markdown is not interpreted as markup on the
  server-rendered paths.
- **Untrusted input.** Query parameters (`?version=`, search queries)
  select among known versions and feed text search; unknown versions
  fall back to the latest; React escapes all interpolated text. The
  copy-as-markdown route serves repository files keyed by validated
  slugs.
- **External resource loading.** None: fonts and assets are local; no
  third-party scripts, analytics, or CDNs.
- **Secrets.** The repository contains no secrets; `.env` is excluded
  from every release artifact (`make_release.py` and the CI checkout),
  and the site needs none to build or serve.
- **Build-time script execution.** The build runs the repository's own
  scripts (`next build`, `build-pages.mjs`) from the committed lockfile
  (`bun install --frozen-lockfile`) — dependency updates are deliberate,
  reviewed changes to the lockfile, not floating ranges.

## MCP endpoint (`/api/mcp`)

- **Read-only by construction.** Every tool is a pure lookup or search
  over repository content: docs, diagnostics catalog, API surface,
  examples, release notes. No tool writes, mutates, or executes.
- **Input validation.** Tool arguments are validated with zod schemas
  (`additionalProperties: false` everywhere); unknown tools, unknown
  versions, unknown slugs, and malformed JSON-RPC produce structured
  errors (JSON-RPC error codes / `isError: true`), never partial data.
- **Resource limits.** The graph-inspection tool caps artifact size
  (256 KiB) and rejects non-object or oversized input before parsing
  anything; JSON-RPC request bodies are size-capped at the transport
  layer. Search tools cap result counts (max 50).
- **Graph artifact validation.** Submitted graphs are parsed and
  validated structurally (schema string, node/edge shapes, referenced
  service names) — inspection only; nothing in a submitted graph is
  executed or stored server-side (the endpoint is stateless).
- **Error information disclosure.** Errors return the JSON-RPC code and
  a message; no stack traces, no filesystem paths, no environment data.
- **Network access.** The endpoint makes no outbound requests; it reads
  the deployed content tree from disk.

## Dependency update policy

| Dependency set | Lockfile | Review cadence |
|----------------|----------|----------------|
| Library runtime | none (Mojo stdlib only) | pinned compiler only |
| Toolchain | `pixi.lock` | changed only by a compiler-evidence release (experiments + full suite) |
| Website | `bun.lock` | quarterly review + immediately on a published advisory affecting `next`/`react`/`zod`; updates are explicit lockfile commits with the full build + lint + site build re-run |
| Python tooling | stdlib + PyYAML | stdlib via CI runners; PyYAML usage reviewed per release |

New dependencies need a justification in the PR that adds them: what it
does, why the standard library or an existing dependency cannot, and its
own dependency footprint.

## Build and release workflows

- **Least privilege.** `ci.yml` runs with `contents: read` only (no
  secrets, no write, no deployment). `release.yml` publishes releases on
  version tags and holds `contents: write` — the minimum needed to
  create the release. `website-pages.yml` holds `contents: read` +
  `pages: write` + `id-token: write` (the Pages deployment minimum).
  No workflow uses repository secrets today.
- **Tag-gated publishing.** Releases publish only from `v*` tags, and
  the release job first validates the tag against
  `release/manifest.json` (`validate_metadata.py --tag`) and runs the
  full test suite before building artifacts — a release cannot ship
  from an unverified tree.
- **Reproducible artifacts.** `scripts/make_release.py` builds the
  archive, `SHA256SUMS`, and the SBOM offline, deterministically, from
  the checkout; the release job attaches all three plus the precompiled
  `.mojoc`.

## Release integrity chain

1. `make_release.py` enumerates the project tree (secrets, VCS state,
   caches, logs, and build output excluded), writes `mjdi-<version>.zip`,
   emits `sbom-<version>.json` (every file with SHA-256, toolchain
   versions, generator identity — `mjdi.sbom/1` schema), then
   `SHA256SUMS` covering archive + SBOM.
2. The installer (`scripts/install.sh`) and every documented manual path
   verify `SHA256SUMS` before use and fail closed on mismatch.
3. The SBOM lets consumers audit exactly what a release contains — file
   count, per-file hashes, and the toolchain the release was built and
   verified with.

## Release signing options

Signing proves **publisher identity** (checksums prove integrity).
Options, in order of operational cost:

1. **GitHub release provenance (current baseline).** Artifacts are
   attached to a GitHub Release created by the pinned workflow from a
   tag validated against the manifest. The audit trail is the workflow
   run log; no cryptographic identity is asserted.
2. **GPG detached signatures.** `gpg --detach-sign --armor` per
   artifact, publishing `<artifact>.asc` alongside; consumers verify
   with a maintained public key. Recommended once a release key is
   provisioned; the key belongs to the release owner, never to CI.
3. **Sigstore/cosign keyless signing.** `cosign sign-blob` on the
   artifacts produces a transparency-log entry tied to the workflow's
   OIDC identity (`id-token: write` is already the minimum for the
   Pages workflow); consumers verify with `cosign verify-blob`. Stronger
   provenance without long-lived keys; requires the workflow to hold the
   signing permission explicitly.

The default tooling does not sign until a key or the keyless workflow
is provisioned for releases — this document is the contract for which
option will be adopted and how consumers will verify.

## Permissions and network minimization

- Library builds, tests, benchmarks, coverage gates, and the
  documentation quality gate run fully offline.
- The installer is the only tool that fetches anything (the archive and
  its checksum from the release), by explicit user command.
- The website makes no outbound requests at build time or run time.
- CI workflows hold the minimum permission set quoted above.

## Security review checklist (per release)

1. `git grep -n "dangerouslySetInnerHTML\|eval(\|Function(" website/src`
   — the result must be the known chart-component theme injection only.
2. `python3 scripts/validate_metadata.py --tag v<version>` — manifest
   consistency across every synced location.
3. Confirm `.env`/secrets are absent from the release SBOM
   (`grep -c '"path": "\.env"' sbom-<version>.json` must be 0).
4. Re-verify `SHA256SUMS` on a fresh clone of the release artifacts.
5. Review the MCP tool list (`tools/call` on the deployed endpoint)
   against the documented schemas — no undocumented tool may exist.
6. Confirm workflow permissions diff against this document.
