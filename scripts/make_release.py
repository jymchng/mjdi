#!/usr/bin/env python3
"""Build the release artifacts: archive, checksums, SBOM (P2-17 / P2-18).

Produces, for the version pinned in release/manifest.json:

- ``dist/mjdi-<version>.zip``      — the release archive: the whole project
  tree rooted at the project root, excluding VCS metadata, secrets,
  caches, dependency installs, build output, and logs.
- ``dist/SHA256SUMS``              — standard ``sha256sum`` format, one line
  per artifact (the archive and the SBOM), so the pair can be verified
  with ``sha256sum -c SHA256SUMS``.
- ``dist/sbom-<version>.json``     — the software bill of materials: every
  file in the archive with its SHA-256, plus the pinned toolchain
  versions and the generator identity.

Everything is derived from the checkout; nothing is downloaded, nothing
is executed from the archive content, and the SBOM is generated before
checksums so both cover the same file set.

Extra release assets (for example the precompiled ``mjdi.mojoc`` and its tarball from
``scripts/build_mojoc.py``) are added to ``SHA256SUMS`` with ``--include PATH`` (repeatable), so
ONE checksum file covers everything attached to the release:

    python3 scripts/make_release.py --include dist/mjdi.mojoc --include dist/mjdi-0.10.0-mojo-1.2.0.tar.gz

Usage: python3 scripts/make_release.py [--out dist] [--include PATH ...]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = json.loads((ROOT / "release" / "manifest.json").read_text())

EXCLUDE_DIRS = {
    ".git", "node_modules", ".next", "out", "__pycache__",
    ".pytest_cache", ".pixi", ".venv", "dist", ".netlify", ".wrangler",
}
EXCLUDE_FILES = {".gitignore", ".env"}
EXCLUDE_SUFFIXES = (".log",)


def excluded(rel: str, is_dir: bool) -> bool:
    parts = rel.split(os.sep)
    if is_dir:
        return parts[-1] in EXCLUDE_DIRS or parts[-1].endswith(EXCLUDE_SUFFIXES)
    if parts[-1] in EXCLUDE_FILES:
        return True
    if parts[-1].endswith(EXCLUDE_SUFFIXES):
        return True
    return any(p in EXCLUDE_DIRS for p in parts[:-1])


def collect() -> list[tuple[Path, str]]:
    entries: list[tuple[Path, str]] = []
    for root, dirs, files in os.walk(ROOT):
        rel_root = os.path.relpath(root, ROOT)
        dirs[:] = [
            d for d in dirs
            if not excluded(os.path.join(rel_root, d), True)
        ]
        for f in sorted(files):
            rel = os.path.join(rel_root, f) if rel_root != "." else f
            if excluded(rel, False):
                continue
            entries.append((Path(root) / f, rel.replace(os.sep, "/")))
    entries.sort(key=lambda e: e[1])
    return entries


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def checksum_lines(paths: list[Path]) -> list[str]:
    """``sha256sum``-format lines (``<hex>  <name>``), in the given order; names must be unique."""
    names = [p.name for p in paths]
    if len(set(names)) != len(names):
        raise SystemExit(f"duplicate asset names in the checksum list: {names}")
    return [f"{sha256_of(p)}  {p.name}" for p in paths]


def stage_includes(includes: list[str], out_dir: Path) -> list[Path]:
    """Resolve ``--include`` paths to files inside ``out_dir`` (copying when they live elsewhere)."""
    staged: list[Path] = []
    for raw in includes:
        src = Path(raw)
        if not src.is_file():
            raise SystemExit(f"--include {raw}: not a file")
        dest = out_dir / src.name
        if src.resolve() != dest.resolve():
            shutil.copy2(src, dest)
        staged.append(dest)
    return staged


def mojo_version() -> str:
    """The pinned compiler version, from pixi (falls back to 'unavailable')."""
    try:
        out = subprocess.run(
            ["pixi", "run", "mojo", "--version"],
            capture_output=True, text=True, cwd=ROOT, timeout=120, check=True,
        )
        return out.stdout.strip() or "unavailable"
    except Exception:
        return "unavailable (pixi env not built on this host)"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default="dist", help="output directory")
    parser.add_argument(
        "--include", action="append", default=[], metavar="PATH",
        help="extra release asset to list in SHA256SUMS (repeatable)",
    )
    args = parser.parse_args()
    out_dir = ROOT / args.out
    out_dir.mkdir(exist_ok=True)

    version = MANIFEST["version"]
    zip_path = out_dir / f"mjdi-{version}.zip"
    sbom_path = out_dir / f"sbom-{version}.json"
    sums_path = out_dir / "SHA256SUMS"

    entries = collect()

    # 1. The archive.
    if zip_path.exists():
        zip_path.unlink()
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for abs_path, arcname in entries:
            z.write(abs_path, arcname)

    # 2. The SBOM (covers exactly the archived file set).
    files = []
    for abs_path, arcname in entries:
        files.append({
            "path": arcname,
            "sha256": sha256_of(abs_path),
            "bytes": abs_path.stat().st_size,
        })
    sbom = {
        "schema": "mjdi.sbom/1",
        "generator": "scripts/make_release.py",
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "component": {
            "name": "mjdi",
            "version": version,
            "title": MANIFEST.get("title"),
            "released": MANIFEST.get("released"),
            "previous_version": MANIFEST.get("previous_version"),
        },
        "toolchain": {
            "target_compiler": MANIFEST.get("target_compiler"),
            "mojo_version_local": mojo_version(),
            "python": platform.python_version(),
        },
        "files": files,
    }
    sbom_path.write_text(json.dumps(sbom, indent=2) + "\n", encoding="utf-8")

    # 3. The checksums (standard sha256sum format: "<hex>  <name>").
    lines = checksum_lines([zip_path, sbom_path, *stage_includes(args.include, out_dir)])
    sums_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(f"archive: {zip_path} ({zip_path.stat().st_size / 1024:.0f} KiB, {len(files)} files)")
    print(f"sbom:    {sbom_path}")
    print(f"sums:    {sums_path}")
    for line in lines:
        print("  " + line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
