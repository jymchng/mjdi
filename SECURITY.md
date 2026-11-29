# Security policy

## Supported versions

| Version | Status |
|---------|--------|
| 0.10.0 | supported (current release) |
| 0.9.0 | supported (previous release, security fixes only) |
| 0.8.0 and older | end of life — upgrade; migration guides exist |

## Reporting a vulnerability

**Do not open a public issue for a security problem.**

Report privately through GitHub's security advisories for this
repository: **jymchng/mjdi → Security → Report a vulnerability**. If you
cannot use the advisory form, contact the maintainers listed in
[OWNERS.md](OWNERS.md) directly and expect an encrypted-reply channel.

Please include: the affected component (library, website, MCP endpoint,
release tooling), the mjdi version and pinned compiler
(`mojo --version`), a minimal reproduction, and your assessment of
impact. You will get an acknowledgement within 5 business days, an
impact assessment within 10, and a fix or a documented mitigation plan
within 30 days for accepted reports. Coordinated disclosure is the
default: we publish the advisory when the fix ships, and credit
reporters who want credit.

## Scope

- **The library** (`mjdi/*.mojo`) — compile-time validation, resolution,
  lifecycle behavior, diagnostics.
- **The documentation website** (`website/`) — versioned docs routes,
  the copy-as-markdown API, the MCP endpoint (`/api/mcp`), the
  playground.
- **Release and distribution tooling** (`scripts/make_release.py`,
  `scripts/install.sh`, the GitHub workflows).

Out of scope: vulnerabilities in the Mojo compiler or the pixi/conda
toolchain itself (report to Modular / prefix.dev respectively), and
problems that require a malicious build environment.

## Hardening baseline

mjdi's runtime is pure Mojo with **zero third-party dependencies**; the
website and tooling dependencies are reviewed and pinned by lockfiles.
The full posture — website attack surface, MCP input validation and
resource limits, dependency update policy, workflow permissions, and
the release integrity chain (SHA256SUMS + SBOM) — is documented in
[docs/security-posture.md](docs/security-posture.md).
