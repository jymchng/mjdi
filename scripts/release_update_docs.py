#!/usr/bin/env python3
"""mjdi release-metadata propagation (P0-01 companion tool).

After editing `release/manifest.json` (the canonical version/title/date),
this script rewrites the mechanical, derivable metadata locations:

- website/package.json                     -> version
- website/src/lib/docs-versions.ts         -> demote previous latest to
                                              archived, insert new latest
- website/src/lib/docs-server.ts           -> add the NAV_BY_VERSION entry
- docs/index.md                            -> the release line
- README.md                                -> the Status line version
- CHANGELOG.md                             -> insert a section-heading stub

It never touches archived doc snapshots, the CHANGELOG section bodies, or
the release prose. Run `python3 scripts/validate_metadata.py` afterwards;
regenerate llms.txt/llms-full.txt with the repository's LLMs scripts before
shipping (they are validated for the versioned-URL fragment).

The CHANGELOG body, the release notes, and the README release summary are
human-written: the stub marks where the body goes.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "release" / "manifest.json"


def propagate() -> int:
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    version = manifest["version"]
    prev = manifest["previous_version"]
    title = manifest["title"]
    released = manifest["released"]

    # 1. website/package.json
    pkg_path = ROOT / "website" / "package.json"
    pkg = json.loads(pkg_path.read_text(encoding="utf-8"))
    pkg["version"] = version
    pkg_path.write_text(json.dumps(pkg, indent=2) + "\n", encoding="utf-8")
    print(f"website/package.json: version -> {version}")

    # 2. docs-versions.ts: demote previous latest, insert new latest.
    dv_path = ROOT / "website" / "src" / "lib" / "docs-versions.ts"
    dv = dv_path.read_text(encoding="utf-8")
    latest_pattern = re.compile(
        r"\{\s*version:\s*\"[^\"]+\",\s*status:\s*\"latest\",\s*"
        r"released:\s*\"[^\"]+\",\s*title:\s*\"[^\"]+\",\s*\},",
        re.DOTALL,
    )
    match = latest_pattern.search(dv)
    if not match:
        print("release_update: could not find the latest DOC_VERSIONS entry", file=sys.stderr)
        return 2
    demoted = match.group(0).replace('status: "latest"', 'status: "archived"')
    new_entry = (
        f'  {{\n    version: "{version}",\n    status: "latest",\n'
        f'    released: "{released}",\n    title: "{title}",\n  }},\n'
    )
    dv = dv[: match.start()] + new_entry + "  " + demoted.lstrip() + dv[match.end():]
    dv_path.write_text(dv, encoding="utf-8")
    print(f"docs-versions.ts: latest -> {version} ({prev} demoted to archived)")

    # 3. docs-server.ts: add the nav mapping for the new version.
    nav_path = ROOT / "website" / "src" / "lib" / "docs-server.ts"
    nav = nav_path.read_text(encoding="utf-8")
    if f'"{version}": DOCS_NAV' not in nav:
        nav, count = re.subn(
            r"(const NAV_BY_VERSION: Record<string, DocSection\[\]> = \{\n)",
            r"\1  \"" + version + r"\": DOCS_NAV,\n",
            nav,
            count=1,
        )
        if count != 1:
            print("release_update: could not insert the NAV_BY_VERSION entry", file=sys.stderr)
            return 2
        nav_path.write_text(nav, encoding="utf-8")
        print(f"docs-server.ts: NAV_BY_VERSION -> {version} added")
    else:
        print(f"docs-server.ts: NAV_BY_VERSION already maps {version}")

    # 4. docs/index.md release line.
    idx_path = ROOT / "docs" / "index.md"
    idx = idx_path.read_text(encoding="utf-8")
    idx_new = re.sub(
        r"The release these documents describe: \*\*mjdi [\d.]+\*\*",
        f"The release these documents describe: **mjdi {version}**",
        idx,
    )
    if idx_new != idx:
        idx_path.write_text(idx_new, encoding="utf-8")
        print(f"docs/index.md: release line -> mjdi {version}")
    else:
        print("docs/index.md: release line already current")

    # 5. README.md status line version.
    readme_path = ROOT / "README.md"
    readme = readme_path.read_text(encoding="utf-8")
    readme_new = re.sub(
        r"- Status: v[\d.]+",
        f"- Status: v{version}",
        readme,
        count=1,
    )
    if readme_new != readme:
        readme_path.write_text(readme_new, encoding="utf-8")
        print(f"README.md: Status line -> v{version} (extend the release summary by hand)")
    else:
        print("README.md: status line already current")

    # 6. CHANGELOG.md: insert the heading stub above the previous section.
    cl_path = ROOT / "CHANGELOG.md"
    cl = cl_path.read_text(encoding="utf-8")
    heading = f"## {version} — {title} ({released})"
    if f"## {version}" not in cl:
        if f"## {prev}" not in cl:
            print(f"release_update: CHANGELOG.md has no '## {prev}' section to insert above", file=sys.stderr)
            return 2
        cl = cl.replace(
            f"## {prev}",
            f"{heading}\n\n(TODO: write the {version} release body — every entry describes\n"
            "implemented, tested behavior; then delete this reminder.)\n\n"
            f"## {prev}",
            1,
        )
        cl_path.write_text(cl, encoding="utf-8")
        print(f"CHANGELOG.md: inserted heading stub {heading!r} (write the body by hand)")
    else:
        print(f"CHANGELOG.md: {version} section already present")

    print("done — now run scripts/validate_metadata.py and regenerate llms.txt/llms-full.txt")
    return 0


if __name__ == "__main__":
    sys.exit(propagate())
