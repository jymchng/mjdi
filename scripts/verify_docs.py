#!/usr/bin/env python3
"""Documentation quality gate (P2-15).

Verifies, reproducibly and without network access:

1. **Code-block classification.** Every fenced code block carries an
   explicit, documented tag. The convention (see docs/testing.md):
   - `mojo`            — a complete, compilable Mojo program. Compiled with
                          `mojo build -I .` by this gate; must succeed.
   - `mojo snippet`    — a partial fragment (context elided); not compiled.
   - `mojo pseudocode` — illustrative; may not be valid Mojo; not compiled.
   - `text` / `output` — illustrative output; not compiled.
   - `sh` / `bash`     — shell transcripts; not executed.
   - bare fences       — console transcripts; allowed, but a bare block
                          whose body looks like Mojo is an error (it must
                          carry an explicit tag).
2. **Compilation.** Every `mojo`-tagged block compiles against the
   repository root (`mojo build -I .`), so documentation examples cannot
   rot silently.
3. **Internal links.** Relative links (markdown targets and images) resolve
   to real files; `#anchor` targets resolve to a heading in the target file
   (GitHub-style slugs, same algorithm as the website renderer).
4. **Versioned pages.** Every archived documentation version named by
   `release/manifest.json` has a snapshot under `website/content/docs/`.
5. **Stale API references.** Identifiers used in Mojo blocks are checked
   against the library's API surface (extracted from `mjdi/*.mojo`); an
   unknown `register_*` / `resolve_*` / `use_*` / `graph_*` / `explain_*`
   style identifier is reported as stale.

Usage:
    python3 scripts/verify_docs.py [--skip-compile] [--mojo PATH]

Exit status is non-zero when any check fails; every failure prints
`path:line: message` so CI output is actionable.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
CONTENT = ROOT / "website" / "content" / "docs"

# Blocks in these files describe past releases; they are link-checked but
# their per-release content is historical and never rewritten.
HISTORICAL = {"changelog.md"}

FENCE_OPEN = re.compile(r"^(`{3,}|~{3,})([^\n]*)$")
MARKDOWN_LINK = re.compile(r"\[([^\]]+)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
HEADING = re.compile(r"^(#{1,6})\s+(.+?)\s*#*$")

# Identifiers that are treated as mjdi API references when they appear in a
# Mojo block. Snake_case families are matched by name (no English-word
# collisions); plain-verb families (resolve/assisted) only in call form
# `resolve[` / `assisted(` so variables like `resolved` do not match.
API_PATTERN = re.compile(
    r"\b(?:register_\w+|override_\w+|use_\w+|explain_\w+|"
    r"add_provider|set_value|create_scope|child_scope)\b"
    r"|\b(?:resolve|assisted|override|explain|graph_\w+|close_scope|open_scope)"
    r"\s*(?:\[|\()"
)


def slugify(text: str) -> str:
    """GitHub-compatible heading slug (mirrors website/src/lib/docs-server.ts)."""
    text = text.lower().strip()
    text = re.sub(r"[`*~]", "", text)
    text = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE)
    text = re.sub(r"[\s_]+", "-", text)
    text = re.sub(r"-+", "-", text)
    return text


def headings_of(path: Path) -> set[str]:
    slugs = set()
    in_fence = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.lstrip().startswith("```"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        m = HEADING.match(line)
        if m:
            slugs.add(slugify(m.group(2)))
    return slugs


def api_surface() -> set[str]:
    """Every def/fn/struct/alias name declared in the library modules."""
    names: set[str] = set()
    for path in (ROOT / "mjdi").glob("*.mojo"):
        for m in re.finditer(
            r"^\s*(?:def|fn|struct|alias|trait)\s+([A-Za-z_]\w*)",
            path.read_text(encoding="utf-8"),
            re.M,
        ):
            names.add(m.group(1))
    return names


def iter_fences(text: str):
    """Yield (line_no, info_string, body, open_fence_line) for each block."""
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = FENCE_OPEN.match(lines[i])
        if not m:
            i += 1
            continue
        fence, info = m.group(1), m.group(2).strip()
        # Find the matching close fence: 3+ copies of the same marker char.
        closer = re.compile(rf"^{re.escape(fence[0])}{{3,}}\s*$")
        j = i + 1
        while j < len(lines) and not closer.match(lines[j]):
            j += 1
        if j >= len(lines):
            yield (i + 1, info, "\n".join(lines[i + 1 :]), True)
            return
        yield (i + 1, info, "\n".join(lines[i + 1 : j]), False)
        i = j + 1


def looks_like_mojo(body: str) -> bool:
    return bool(
        re.search(r"\b(fn|def|struct|alias|trait)\s+[A-Za-z_]\w*", body)
        or re.search(r"\.\s*(register|resolve|inject|use_)\w*\[", body)
    )


def check_links(path: Path, problems: list[str]) -> None:
    text = path.read_text(encoding="utf-8")
    in_fence = False
    for line_no, raw_line in enumerate(text.splitlines(), start=1):
        if raw_line.lstrip().startswith("```"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        # Ignore inline-code spans: `[x](y)` inside backticks is prose, not a link.
        stripped = re.sub(r"`[^`]*`", "", raw_line)
        for match in MARKDOWN_LINK.finditer(stripped):
            target = match.group(2)
            if target.startswith(("http://", "https://", "mailto:")):
                continue  # external; no network policy
            if target.startswith(("mjdi://", "/")):
                # mjdi:// resource URIs and site-rooted URLs (/playground,
                # /docs/<version>/...) are resolved by the website, not by
                # the filesystem.
                continue
            clean = target.split("#", 1)
            rel, anchor = (clean[0], clean[1] if len(clean) > 1 else None)
            if not rel:
                # Pure-anchor link into the same file.
                if anchor and slugify(anchor) not in headings_of(path):
                    problems.append(f"{path}:{line_no}: broken anchor #{anchor}")
                continue
            resolved = (path.parent / rel).resolve()
            if not resolved.exists():
                problems.append(f"{path}:{line_no}: broken link {target}")
                continue
            if anchor and resolved.is_file():
                if slugify(anchor) not in headings_of(resolved):
                    problems.append(
                        f"{path}:{line_no}: anchor #{anchor} not found in {rel}"
                    )


def check_blocks(
    path: Path,
    problems: list[str],
    api: set[str],
    compile_queue: list[tuple[Path, int, str]],
) -> None:
    text = path.read_text(encoding="utf-8")
    for line_no, info, body, unclosed in iter_fences(text):
        if unclosed:
            problems.append(f"{path}:{line_no}: unclosed code fence")
        if info == "mojo":
            if not re.search(r"\b(fn|def) main\b", body):
                problems.append(
                    f"{path}:{line_no}: `mojo` block has no main() — tag it "
                    "`mojo snippet` or `mojo pseudocode`, or make it standalone"
                )
            else:
                compile_queue.append((path, line_no, body))
        elif info in ("mojo snippet", "mojo pseudocode"):
            pass  # explicitly illustrative; never compiled
        elif info == "":
            if looks_like_mojo(body):
                problems.append(
                    f"{path}:{line_no}: untagged Mojo block — use `mojo`, "
                    "`mojo snippet` or `mojo pseudocode`"
                )
        # text/output/sh/bash/json/yaml/dot/python: informational, skip.
        for ident in API_PATTERN.findall(body):
            ident = re.sub(r"[\s(\[]+$", "", ident)  # strip call-form suffix
            if ident not in api:
                problems.append(
                    f"{path}:{line_no}: stale API reference `{ident}` "
                    "(not found in mjdi/*.mojo)"
                )


def compile_blocks(
    queue: list[tuple[Path, int, str]],
    mojo_bin: str,
    problems: list[str],
) -> None:
    workdir = Path(tempfile.mkdtemp(prefix="mjdi_docs_"))
    try:
        for idx, (path, line_no, body) in enumerate(queue):
            src = workdir / f"block_{idx:03d}.mojo"
            src.write_text(body, encoding="utf-8")
            out = workdir / f"out_{idx:03d}"
            proc = subprocess.run(
                [mojo_bin, "build", "-I", str(ROOT), str(src), "-o", str(out)],
                capture_output=True,
                text=True,
                cwd=ROOT,
                timeout=120,
            )
            if proc.returncode != 0:
                first = (proc.stderr or proc.stdout).strip().splitlines()
                detail = first[0] if first else "unknown compiler failure"
                problems.append(
                    f"{path}:{line_no}: `mojo` block failed to compile: {detail}"
                )
    finally:
        shutil.rmtree(workdir, ignore_errors=True)


def check_versioned_pages(manifest: dict, problems: list[str]) -> None:
    versions = [d["version"] for d in manifest["doc_versions"]]
    latest = manifest["version"]
    for version in versions:
        if version == latest:
            continue  # served live from docs/
        snapshot = CONTENT / version / "index.md"
        if not snapshot.exists():
            problems.append(
                f"website/content/docs/{version}/: missing archived snapshot "
                f"(release/manifest.json lists it)"
            )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--skip-compile", action="store_true",
                        help="skip `mojo build` of standalone blocks")
    parser.add_argument("--mojo", default="mojo", help="mojo binary path")
    args = parser.parse_args()

    problems: list[str] = []
    api = api_surface()

    doc_files = sorted(DOCS.glob("*.md")) + [ROOT / "README.md"]
    compile_queue: list[tuple[Path, int, str]] = []
    for path in doc_files:
        if not path.exists():
            problems.append(f"{path}: missing")
            continue
        check_links(path, problems)
        check_blocks(path, problems, api, compile_queue)

    manifest = json.loads((ROOT / "release" / "manifest.json").read_text())
    check_versioned_pages(manifest, problems)

    if compile_queue and not args.skip_compile:
        mojo = shutil.which(args.mojo) or args.mojo
        if not Path(mojo).exists() and not shutil.which(args.mojo):
            problems.append(
                "verify_docs: mojo binary not found — pass --mojo PATH or --skip-compile"
            )
        else:
            compile_blocks(compile_queue, mojo, problems)
    elif args.skip_compile:
        print(f"verify_docs: --skip-compile; {len(compile_queue)} blocks not compiled")

    for problem in problems:
        print("FAIL " + problem)
    print(
        f"verify_docs: {len(doc_files)} files, {len(compile_queue)} standalone "
        f"blocks compiled, {len(problems)} problem(s)"
    )
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
