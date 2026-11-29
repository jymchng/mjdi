#!/usr/bin/env python3
"""mjdi release-metadata validator (P0-01).

Validates every version/metadata declaration in the repository against the
canonical release manifest (`release/manifest.json`). CI runs this with
`--check` and fails on any drift; the release workflow additionally passes
`--tag vX.Y.Z` so a release cannot publish under a version the manifest
does not declare.

Checked locations (P0-01 acceptance criteria):
- CHANGELOG.md: the manifest version has a `## <version> — <title> (<released>)`
  section heading, and the previous version's heading still exists.
- website/package.json: `version` equals the manifest version.
- website/src/lib/docs-versions.ts: the DOC_VERSIONS list matches the
  manifest's doc_versions (newest first, same versions/dates/titles/status).
- website/src/lib/docs-server.ts: every doc version has a nav mapping.
- docs/index.md: the release line names the manifest version and compiler.
- README.md: the status line names the manifest version.
- llms.txt / llms-full.txt: the versioned-URL fragment `/docs/<version>/` is
  present.
- diagnostics/catalog.json: the schema marker is present.
- (with --tag) the tag equals `v<manifest version>`.

Intentional mismatches are allowed and enforced: archived documentation
snapshots under website/content/docs/<old-version>/ are historical and are
NEVER rewritten or validated against the current version.

Usage:
    python3 scripts/validate_metadata.py [--tag v0.9.0]
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "release" / "manifest.json"


def fail(problems: list[str], msg: str) -> None:
    problems.append(msg)


def check_changelog(manifest: dict, problems: list[str]) -> None:
    text = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    version = manifest["version"]
    heading = re.compile(
        rf"^## {re.escape(version)} — {re.escape(manifest['title'])} \({re.escape(manifest['released'])}\)\s*$",
        re.MULTILINE,
    )
    if not heading.search(text):
        fail(
            problems,
            f"CHANGELOG.md has no '## {version} — {manifest['title']} ({manifest['released']})' section heading",
        )
    prev = manifest.get("previous_version")
    if prev and f"## {prev}" not in text:
        fail(problems, f"CHANGELOG.md lost the previous {prev} section heading")


def check_website_package(manifest: dict, problems: list[str]) -> None:
    pkg = json.loads((ROOT / "website" / "package.json").read_text(encoding="utf-8"))
    if pkg.get("version") != manifest["version"]:
        fail(
            problems,
            f"website/package.json version is {pkg.get('version')!r}, manifest says {manifest['version']!r}",
        )


def check_doc_versions(manifest: dict, problems: list[str]) -> None:
    ts_path = ROOT / "website" / "src" / "lib" / "docs-versions.ts"
    ts = ts_path.read_text(encoding="utf-8")
    # Extract each DOC_VERSIONS object literal.
    blocks = re.findall(
        r"\{\s*version:\s*\"([^\"]+)\",\s*status:\s*\"(latest|archived)\",\s*"
        r"released:\s*\"([^\"]+)\",\s*title:\s*\"([^\"]+)\",?\s*\}",
        ts,
        re.DOTALL,
    )
    expected = [(d["version"], d["status"], d["released"], d["title"]) for d in manifest["doc_versions"]]
    got = [(v, s, r, t) for (v, s, r, t) in blocks]
    if got[: len(expected)] != expected:
        fail(
            problems,
            "website/src/lib/docs-versions.ts DOC_VERSIONS does not match manifest doc_versions "
            f"(expected newest-first {expected}, found {got[: len(expected)]})",
        )
    if not any(v == manifest["version"] and s == "latest" for (v, s, r, t) in got):
        fail(problems, f"docs-versions.ts has no latest entry for {manifest['version']}")


def check_docs_server_nav(manifest: dict, problems: list[str]) -> None:
    ts = (ROOT / "website" / "src" / "lib" / "docs-server.ts").read_text(encoding="utf-8")
    for d in manifest["doc_versions"]:
        if f'"{d["version"]}":' not in ts:
            fail(
                problems,
                f"website/src/lib/docs-server.ts has no nav mapping for {d['version']}",
            )


def check_docs_index(manifest: dict, problems: list[str]) -> None:
    text = (ROOT / "docs" / "index.md").read_text(encoding="utf-8")
    if f"mjdi {manifest['version']}" not in text:
        fail(problems, f"docs/index.md does not name the release 'mjdi {manifest['version']}'")
    build = manifest["target_compiler"]["build"]
    if build not in text:
        fail(problems, f"docs/index.md does not record the target compiler build {build}")


def check_readme(manifest: dict, problems: list[str]) -> None:
    text = (ROOT / "README.md").read_text(encoding="utf-8")
    if f"Status: v{manifest['version']}" not in text:
        fail(problems, f"README.md status line does not name v{manifest['version']}")


def check_llms(manifest: dict, problems: list[str]) -> None:
    for name in ("llms.txt", "llms-full.txt"):
        path = ROOT / name
        if not path.exists():
            fail(problems, f"{name} is missing (regenerate it after metadata updates)")
            continue
        text = path.read_text(encoding="utf-8")
        if f"/docs/{manifest['version']}/" not in text:
            fail(
                problems,
                f"{name} does not reference the versioned docs URL /docs/{manifest['version']}/",
            )


def check_catalog(manifest: dict, problems: list[str]) -> None:
    catalog_path = ROOT / "diagnostics" / "catalog.json"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    if catalog.get("schema") != "mjdi.diagnostics/1":
        fail(problems, "diagnostics/catalog.json has an unexpected schema marker")


def check_tag(manifest: dict, tag: str, problems: list[str]) -> None:
    expected = f"v{manifest['version']}"
    if tag != expected:
        fail(problems, f"release tag {tag!r} does not match the manifest version (expected {expected!r})")


def main() -> int:
    import argparse

    global ROOT, MANIFEST
    parser = argparse.ArgumentParser(prog="validate_metadata")
    parser.add_argument("--tag", default=None, help="release tag (vX.Y.Z) to verify against the manifest")
    parser.add_argument("--root", default=None, help="repository root to validate (defaults to this script's repository)")
    args = parser.parse_args()

    if args.root:
        ROOT = Path(args.root).resolve()
        MANIFEST = ROOT / "release" / "manifest.json"

    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    if manifest.get("schema") != "mjdi.release/1":
        print("validate_metadata: release/manifest.json has an unexpected schema marker", file=sys.stderr)
        return 2

    problems: list[str] = []
    for check in (
        check_changelog,
        check_website_package,
        check_doc_versions,
        check_docs_server_nav,
        check_docs_index,
        check_readme,
        check_llms,
        check_catalog,
    ):
        try:
            check(manifest, problems)
        except (FileNotFoundError, NotADirectoryError) as exc:
            fail(problems, f"required file missing or unreadable: {exc}")
        except (json.JSONDecodeError, UnicodeDecodeError) as exc:
            fail(problems, f"required file is not valid: {exc}")
    if args.tag:
        check_tag(manifest, args.tag, problems)

    if problems:
        print(f"validate_metadata: {len(problems)} metadata problem(s):", file=sys.stderr)
        for p in problems:
            print(f"  - {p}", file=sys.stderr)
        print(
            "The canonical source is release/manifest.json — update the synced locations to match it "
            "(see docs/release-metadata.md).",
            file=sys.stderr,
        )
        return 1
    print(
        f"release metadata: consistent (v{manifest['version']} — {manifest['title']}, "
        f"{len(manifest['doc_versions'])} doc versions, compiler {manifest['target_compiler']['version']} "
        f"({manifest['target_compiler']['build']}))"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
