# Package distribution (P2-17)

How mjdi is distributed, what the surrounding Mojo package ecosystem
supports today (pinned toolchain: `mojo 1.2.0 (2016d0cd)`), and the
reproducible installation path this repository ships. The honest
headline: **there is no central Mojo library registry to publish to**, so
mjdi distributes checksummed release archives with a version-pinned,
reproducible source-based installation.

## The ecosystem, reviewed

| Mechanism | Status for mjdi | Notes |
|-----------|-----------------|-------|
| **pixi + `mojoproject.toml`** | supported (toolchain + project manifest) | The Mojo SDK itself installs through pixi/conda channels; mjdi's `mojoproject.toml` pins the compiler (`mojo 1.2.0 (2016d0cd)`) and `pixi.lock` pins the environment byte-for-byte. This is the supported way to get a **reproducible toolchain**, and mjdi builds on it. |
| **A central library registry** (crates.io / npm equivalent) | **does not exist** for Mojo libraries on this toolchain | mjdi does not invent one and does not depend on one. Any registry-style workflow in this document is deliberately absent. |
| **Git dependencies** | usable by consumers | Consumers who already run pixi can depend on mjdi through a pinned git revision of this repository, vendoring the tree into their own project — practical, version-pinned, no registry required. |
| **Release archives** | the mjdi distribution channel | Every release ships `mjdi-<version>.zip` (the whole project tree, rooted at the project root) plus `SHA256SUMS` and an SBOM — see [Integrity](#integrity-checksums-sbom-signing). |
| **Operating-system packages** | out of scope | mjdi is a source library; packaging it for distro repos adds nothing over the archive. |

## Recommended installation path

### 1. The installer (download, verify, extract, smoke-test)

```sh
curl -fsSL -o install.sh https://raw.githubusercontent.com/jymchng/mjdi/v0.10.0/scripts/install.sh
bash install.sh --version 0.10.0 --dest vendor/mjdi
```

The script (`scripts/install.sh`):

1. resolves the release (explicit `--version`, or the latest tag from
   GitHub's releases API),
2. downloads `mjdi-<version>.zip` **and** `SHA256SUMS` from the same
   release,
3. verifies the archive's SHA-256 (fails hard on mismatch),
4. extracts into `--dest` (default `vendor/mjdi`),
5. optionally smoke-builds a probe against the vendored tree with pixi.

Only the archive and its checksum are fetched — no other network access,
nothing is executed from the archive, no state is written outside
`--dest`. The offline variant works from a previously fetched archive:

```sh
bash install.sh --from mjdi-0.10.0.zip --dest vendor/mjdi
```

### 2. Manual vendoring (fully offline)

Fetch the archive once through any channel, verify the checksum by
hand, and copy the tree into your project:

```sh
sha256sum -c SHA256SUMS          # "mjdi-0.10.0.zip: OK"
unzip mjdi-0.10.0.zip -d vendor/mjdi
cd vendor/mjdi && pixi install -e default
pixi run mojo build -I . your-app.mojo
```

### 3. Git submodule / pinned git dependency

Pin an exact release tag:

```sh
git submodule add https://github.com/jymchng/mjdi vendor/mjdi
git -C vendor/mjdi checkout v0.10.0
```

The tag is the version pin; the commit hash your submodule records is
the content pin. Verify the vendored tree against the release checksum
of the same version before committing the submodule bump.

## Version selection and pinning

- **Release tags** are `v<semver>` (`v0.10.0`); archives are named
  `mjdi-<version>.zip` with the version repeated in the checksum file.
- **`release/manifest.json`** is the machine-readable version source:
  the current version, the previous version, the release date, the
  pinned compiler, and the list of every archived documentation version.
  Validate any checkout against it: `python3 scripts/validate_metadata.py --tag v<version>`.
- **The toolchain is pinned independently** by `mojoproject.toml` +
  `pixi.lock`: the compiler version does not float with mjdi releases.
  mjdi 0.10.0 targets `mojo 1.2.0 (2016d0cd)`; the verified/ci-verified
  platform tiers are recorded in [compiler compatibility](compiler-compatibility.md).

## Reproducible installation

- The archive content is the project tree exactly as released — no
  generated-at-build-time files, no local state; `mojoproject.toml`,
  `pixi.lock`, and the full source, tests, and docs travel together.
- `pixi install -e default` reproduces the toolchain environment from
  `pixi.lock` on any supported platform (Linux x64/ARM64, macOS ARM64 —
  the CI matrix compiles the full suite on all three).
- The suite itself is the reproducibility probe: a correct install runs
  `bash scripts/run_tests.sh` green (114/114 checks for 0.10.0).

## Offline installation

Vendor the archive (path 2 above); everything except the archive
download then happens locally. `pixi` caches packages after the first
install, so repeated `pixi install` runs work offline once the lockfile
environment is cached. mjdi's own build and test steps never touch the
network.

## Integrity: checksums, SBOM, signing

- **Checksums.** Every release publishes `SHA256SUMS` covering the
  archive; the installer verifies it and fails closed. Regenerate the
  pair from a checkout with `python3 scripts/make_release.py`.
- **SBOM.** Each release ships a software bill of materials
  (`sbom-<version>.json`: every file with its SHA-256, the toolchain
  versions, and the generator) — the integrity counterpart to the
  source archive. See [Security posture](security-posture.md).
- **Signing.** Release signing options (GPG / Sigstore) are documented,
  with the trade-offs, in [Security posture → Release signing](security-posture.md#release-signing-options);
  signatures are an opt-in publishers-side step and are not produced by
  the default tooling until a signing key is provisioned for releases.

## Known limitations

- **No registry resolution.** Version conflicts and upgrades are managed
  by the consumer (submodule bumps, re-vendoring); nothing auto-resolves
  mjdi against other libraries' requirements.
- **No semantic-version dependency solver.** Consumers read
  `release/manifest.json` and the changelog to pick versions; mjdi's own
  compatibility contract (which compiler is verified) is pinned, not
  ranged.
- **The installer trusts the release channel.** Checksums prove
  download integrity, not publisher identity — that is the signing
  story above, which requires a provisioned key.
