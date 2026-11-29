#!/usr/bin/env python3
"""Regenerate llms-full.txt from the curated llms.txt index (P0-01 flow).

llms.txt is the curated, hand-maintained index: header + page list. This
script derives llms-full.txt deterministically from that index: the same
header, then every listed page's full content under a SOURCE banner, in
index order. Rerun after any docs change that should reach the LLM bundle:

    python3 scripts/gen_llms.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INDEX = ROOT / "llms.txt"
FULL = ROOT / "llms-full.txt"

PAGE_LINK = re.compile(r"^- \[[^\]]+\]\(([^)]+)\):", re.M)
BANNER = "=" * 78


def main() -> int:
    index = INDEX.read_text(encoding="utf-8")
    header = index.split("## Docs", 1)[0].rstrip()
    paths = PAGE_LINK.findall(index)
    if not paths:
        print("gen_llms: no pages found in llms.txt")
        return 2

    parts = [header, "", "Generated file: the complete mjdi documentation set concatenated in", "reading order. Source of truth: the individual files in the repository", "(see llms.txt for the curated link index).", "", BANNER]
    for rel in paths:
        path = ROOT / rel
        if not path.exists():
            print(f"gen_llms: listed page does not exist: {rel}")
            return 2
        content = path.read_text(encoding="utf-8").rstrip()
        parts.append(f"SOURCE: {rel}")
        parts.append(BANNER)
        parts.append("")
        parts.append(content)
        parts.append("")
        parts.append(BANNER)
        parts.append("")

    FULL.write_text("\n".join(parts) + "\n", encoding="utf-8")
    print(f"gen_llms: wrote {FULL} ({len(paths)} pages, {FULL.stat().st_size // 1024} KiB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
