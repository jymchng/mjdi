#!/usr/bin/env python3
"""Freezes the current documentation set as an archived website version.

Run when a new mjdi release becomes the website's "latest": snapshot the
OUTGOING version so it keeps serving as a frozen archive.

    python3 scripts/snapshot_archived_docs.py 0.7.0

Copies mjdi/docs/*.md into website/content/docs/<version>/ (creating the
directory if needed). After snapshotting, add the new release to
src/lib/docs-versions.ts (DOC_VERSIONS) and src/lib/docs-server.ts
(NAV_BY_VERSION) — the two maps the site renders from.
"""
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
WEBSITE = HERE.parent
REPO_DOCS = WEBSITE.parent / "docs"
CONTENT = WEBSITE / "content" / "docs"


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    version = sys.argv[1]
    if not version.isdigit() or version.count(".") != 2:
        print(f"error: expected a version like 0.7.0, got {version!r}")
        return 2
    target = CONTENT / version
    if target.exists():
        print(f"error: content/docs/{version} already exists (archived versions never change)")
        return 1
    target.mkdir(parents=True)
    copied = 0
    for md in sorted(REPO_DOCS.glob("*.md")):
        shutil.copy2(md, target / md.name)
        copied += 1
    print(f"snapshot_archived_docs: copied {copied} files into content/docs/{version}/")
    print("next: add the new release to DOC_VERSIONS and NAV_BY_VERSION")
    return 0


if __name__ == "__main__":
    sys.exit(main())
