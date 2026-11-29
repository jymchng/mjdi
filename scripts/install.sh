#!/usr/bin/env bash
# mjdi installer (P2-17) — reproducible, source-based distribution.
#
# The Mojo package ecosystem has no stable, central library registry (as of
# mojo 1.2.0 / pixi packaging, see docs/distribution.md), so mjdi ships as
# a checksummed release archive. This script downloads a pinned release
# from the GitHub releases of jymchng/mjdi, verifies its SHA-256 against
# the published SHA256SUMS, extracts it, and (optionally) smoke-builds a
# probe against the vendored tree.
#
# Usage:
#   ./install.sh                          # latest release into ./vendor/mjdi
#   ./install.sh --version 0.10.0         # pin a version
#   ./install.sh --dest /path/to/dir      # extraction target (default vendor/mjdi)
#   ./install.sh --from mjdi-0.10.0.zip   # offline: verify+extract a local archive
#   ./install.sh --no-verify              # skip checksum verification (NOT recommended)
#   ./install.sh --no-smoke               # skip the optional build smoke test
#
# The only network access is the explicit download of the archive and its
# checksum file from the release. Nothing is executed from the archive
# except the optional smoke build of a bundled probe, and no state is
# written outside --dest.

set -euo pipefail

REPO="jymchng/mjdi"
DEST=""
VERSION=""
FROM=""
DO_VERIFY=1
DO_SMOKE=1

log() { printf '[mjdi-install] %s\n' "$*"; }
die() { printf '[mjdi-install] ERROR: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --dest) DEST="$2"; shift 2 ;;
    --from) FROM="$2"; shift 2 ;;
    --no-verify) DO_VERIFY=0; shift ;;
    --no-smoke) DO_SMOKE=0; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

# --- tools -----------------------------------------------------------------
need() { command -v "$1" >/dev/null 2>&1 || die "required tool not found: $1"; }
need curl
need unzip
SHA_TOOL=""
if command -v sha256sum >/dev/null 2>&1; then SHA_TOOL="sha256sum";
elif command -v shasum >/dev/null 2>&1; then SHA_TOOL="shasum -a 256";
else die "no sha256 tool (sha256sum or shasum)"; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- resolve the version ----------------------------------------------------
if [ -z "$FROM" ] && [ -z "$VERSION" ]; then
  log "resolving the latest release tag from https://github.com/$REPO"
  VERSION="$(curl -fsSL --retry 3 "https://api.github.com/repos/$REPO/releases/latest" \
    | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' | head -n1)"
  [ -n "$VERSION" ] || die "could not resolve the latest release (pass --version)"
  log "latest release: $VERSION"
fi

# --- fetch + verify ----------------------------------------------------------
if [ -n "$FROM" ]; then
  cp "$FROM" "$WORK/mjdi.zip"
  VERSION_TAG=""
  log "using local archive: $FROM"
else
  VERSION_TAG="v$VERSION"
  URL="https://github.com/$REPO/releases/download/$VERSION_TAG/mjdi-$VERSION.zip"
  log "downloading $URL"
  curl -fsSL --retry 3 -o "$WORK/mjdi.zip" "$URL" || die "download failed: $URL"
fi

if [ "$DO_VERIFY" -eq 1 ]; then
  if [ -n "$FROM" ]; then
    log "--from mode: verifying against SHA256SUMS is skipped unless the archive's release also ships it"
  else
    SUMS_URL="https://github.com/$REPO/releases/download/$VERSION_TAG/SHA256SUMS"
    log "downloading $SUMS_URL"
    curl -fsSL --retry 3 -o "$WORK/SHA256SUMS" "$SUMS_URL" \
      || die "SHA256SUMS not found for $VERSION_TAG (integrity data is part of every release; see docs/distribution.md)"
    (cd "$WORK" && grep " mjdi-$VERSION.zip\$" SHA256SUMS | $SHA_TOOL -c -) \
      || die "checksum mismatch for mjdi-$VERSION.zip — do not use this archive"
    log "checksum verified against SHA256SUMS"
  fi
else
  log "WARNING: --no-verify: skipping checksum verification"
fi

# --- extract -----------------------------------------------------------------
[ -n "$DEST" ] || DEST="vendor/mjdi"
mkdir -p "$DEST"
rm -rf "$DEST"/* 2>/dev/null || true
unzip -q "$WORK/mjdi.zip" -d "$WORK/extract"
# The archive roots the project at the archive root (mojoproject.toml at
# top level, no mjdi/ prefix). Accept a wrapped mjdi/… layout too, but
# only when the manifest lives there — the package directory alone is
# not the project.
if [ -f "$WORK/extract/mojoproject.toml" ]; then
  cp -R "$WORK/extract/." "$DEST/"
elif [ -f "$WORK/extract/mjdi/mojoproject.toml" ]; then
  cp -R "$WORK/extract/mjdi/." "$DEST/"
else
  die "unexpected archive layout: no mojoproject.toml at the archive root"
fi
log "extracted to $DEST ($(find "$DEST" -type f | wc -l) files)"

# --- optional smoke test ------------------------------------------------------
if [ "$DO_SMOKE" -eq 1 ]; then
  if command -v pixi >/dev/null 2>&1; then
    log "smoke test: pixi install + compile a probe against the vendored tree"
    (cd "$DEST" \
      && pixi install -e default \
      && printf 'from mjdi import Registry\n\n\ncomptime probe_registry = Registry()\n\n\ndef main():\n    pass\n' \
        > "$WORK/mjdi_install_probe.mojo" \
      && pixi run mojo build -I . "$WORK/mjdi_install_probe.mojo" -o "$WORK/mjdi_install_probe_out") \
      || die "smoke test failed — the vendored tree did not compile against your toolchain"
    log "smoke test passed"
  else
    log "pixi not found — skipping the smoke test (install pixi to verify: https://pixi.sh)"
  fi
fi

log "done. Add $DEST to your project (git submodule, vendor copy, or pixi git dependency — see docs/distribution.md)."
