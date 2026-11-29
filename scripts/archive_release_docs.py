#!/usr/bin/env python3
"""Snapshot an archived documentation version from its release zip.

Extracts ``docs/*.md`` from ``mjdi-<version>.zip`` into
``website/content/docs/<version>/`` — the frozen snapshot the website
serves for every archived release (the latest version is served live
from ``docs/``). The snapshot is never rewritten after extraction.

Usage:
    python3 scripts/snapshot_archived_docs.py <version> <path-to-release.zip>

Refuses to overwrite an existing snapshot unless --force is given
(archives are frozen by design).
"""

from __future__ import annotations

import argparse
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "website" / "content" / "docs"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("version", help="documentation version, e.g. 0.9.0")
    parser.add_argument("zip", help="path to the release zip (mjdi-<version>.zip)")
    parser.add_argument("--force", action="store_true",
                        help="replace an existing snapshot")
    args = parser.parse_args()

    target = CONTENT / args.version
    if target.exists() and not args.force:
        print(f"refusing: {target} already exists (use --force to replace)")
        return 2

    with tempfile.TemporaryDirectory() as work:
        with zipfile.ZipFile(args.zip) as z:
            members = [m for m in z.namelist()
                       if m.startswith("docs/") and m.endswith(".md")]
            if not members:
                print(f"refusing: {args.zip} has no docs/*.md entries")
                return 2
            z.extractall(work, members=members)
        src = Path(work) / "docs"
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(src, target)

    pages = sorted(p.stem for p in target.glob("*.md"))
    print(f"snapshot {args.version}: {len(pages)} pages -> {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
