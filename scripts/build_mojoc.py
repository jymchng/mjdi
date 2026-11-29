#!/usr/bin/env python3
"""Precompile mjdi into a distributable ``.mojoc`` and prove it works without the sources.

Why this script exists (all three facts were verified against Mojo 1.2.0):

1. ``mojo precompile`` parses EVERY module, while ``mojo run -I .`` only compiles what a program
   uses. Source errors in rarely used code therefore pass the test suite and break the release.
   Building the package on every push (CI runs this script) catches that.
2. The module name embedded in a ``.mojoc`` is the stem of the ``-o`` file name. A file written as
   ``mjdi-0.10.0.mojoc`` can only be imported as ``mjdi-0.10.0`` ("unable to locate module
   'mjdi'"), so the artifact MUST be named exactly ``mjdi.mojoc``. The version lives in the
   tarball name and BUILD-INFO.json instead.
3. A ``.mojoc`` is tied to the compiler that produced it (loading it with another compiler
   version errors) but is not architecture specific. One build therefore serves every platform
   that runs the same compiler; the release workflow smoke-tests it on each.

Outputs in ``--out`` (default ``dist``):

    mjdi.mojoc                              the precompiled package (import name: mjdi)
    mjdi-<version>-mojo-<compiler>.tar.gz   mjdi.mojoc + LICENSE + BUILD-INFO.json (deterministic)
    SHA256SUMS-mojoc                        sha256sum-format lines for the two files above

Usage:
    python3 scripts/build_mojoc.py                       # build + smoke test
    python3 scripts/build_mojoc.py --smoke-only dist     # re-test an existing dist/mjdi.mojoc
    MOJO="pixi run mojo" python3 scripts/build_mojoc.py  # choose the compiler command

The smoke test copies ``examples/e2e_example.mojo`` into an empty directory next to ``mjdi.mojoc``
and runs it with ``-I <that directory>``: the source tree is not on the import path, so only the
precompiled package can satisfy ``from mjdi import ...``.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = "mjdi"
ARTIFACT = f"{PACKAGE}.mojoc"
SMOKE_SOURCE = ROOT / "examples" / "e2e_example.mojo"
SMOKE_EXPECTED = "[info] User-42"


def mojo_command() -> list[str]:
    """The compiler command: $MOJO (shell-split), else ``mojo`` on PATH, else ``pixi run mojo``."""
    explicit = os.environ.get("MOJO")
    if explicit:
        return shlex.split(explicit)
    if shutil.which("mojo"):
        return ["mojo"]
    return ["pixi", "run", "mojo"]


def anchored(cmd: list[str]) -> list[str]:
    """`pixi run ...` discovers its manifest from the CWD; the smoke test runs in a temp directory,
    so pin the manifest explicitly. Other compiler commands are returned unchanged."""
    if len(cmd) >= 2 and Path(cmd[0]).name == "pixi" and cmd[1] == "run" and "--manifest-path" not in cmd:
        return [cmd[0], "run", "--manifest-path", str(ROOT / "mojoproject.toml"), *cmd[2:]]
    return cmd


def parse_mojo_version(text: str) -> tuple[str, str]:
    """``Mojo 1.2.0 (2016d0cd)`` -> ``("1.2.0", "2016d0cd")``."""
    match = re.search(r"(\d+\.\d+\.\d+(?:[-+.][0-9A-Za-z.]+)?)\s*\(([0-9a-f]+)\)", text)
    if not match:
        raise SystemExit(f"cannot parse a Mojo version from {text!r}")
    return match.group(1), match.group(2)


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run(cmd: list[str], **kwargs) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, capture_output=True, text=True, check=False, **kwargs)


def precompile(mojo: list[str], out_dir: Path) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / ARTIFACT  # the file name IS the import name: never add a version here
    if target.exists():
        target.unlink()
    done = run([*mojo, "precompile", PACKAGE, "-o", str(target)], cwd=ROOT)
    if done.returncode != 0 or not target.is_file():
        sys.stderr.write(done.stdout + done.stderr)
        raise SystemExit(f"mojo precompile failed (exit {done.returncode}); see the compiler errors above")
    return target


def smoke_test(mojo: list[str], mojoc: Path) -> str:
    """Run an example that imports mjdi using ONLY the precompiled package. Returns its output."""
    if mojoc.name != ARTIFACT:
        raise SystemExit(f"artifact must be named {ARTIFACT} to be importable as '{PACKAGE}', got {mojoc.name}")
    with tempfile.TemporaryDirectory(prefix="mjdi-smoke-") as tmp:
        work = Path(tmp)
        (work / "lib").mkdir()
        shutil.copy2(mojoc, work / "lib" / ARTIFACT)
        shutil.copy2(SMOKE_SOURCE, work / "app.mojo")
        done = run([*anchored(mojo), "run", "-I", "lib", "app.mojo"], cwd=work)
        output = done.stdout + done.stderr
        if done.returncode != 0 or SMOKE_EXPECTED not in output:
            sys.stderr.write(output)
            raise SystemExit(
                f"smoke test failed: the precompiled package did not run {SMOKE_SOURCE.name} "
                f"(exit {done.returncode}, expected {SMOKE_EXPECTED!r})"
            )
        return output


def build_info(version: str, compiler: str, build: str, mojoc: Path, commit: str | None) -> dict:
    return {
        "schema": "mjdi.mojoc/1",
        "package": PACKAGE,
        "version": version,
        "import_name": PACKAGE,
        "file": ARTIFACT,
        "sha256": sha256_of(mojoc),
        "bytes": mojoc.stat().st_size,
        "compiler": {"name": "Mojo", "version": compiler, "build": build},
        "compiler_note": "A .mojoc only loads with the compiler version that produced it; it is not architecture specific.",
        "source_commit": commit,
        "usage": f"mkdir -p lib && cp {ARTIFACT} lib/ && mojo run -I lib your_app.mojo",
    }


def make_tarball(path: Path, members: dict[str, bytes]) -> None:
    """Deterministic .tar.gz: sorted members, zeroed mtime/owner, fixed modes, no gzip timestamp."""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.PAX_FORMAT) as tar:
        for name in sorted(members):
            info = tarfile.TarInfo(name)
            info.size = len(members[name])
            info.mtime = 0
            info.mode = 0o644
            info.uid = info.gid = 0
            info.uname = info.gname = ""
            tar.addfile(info, io.BytesIO(members[name]))
    with path.open("wb") as handle:
        with gzip.GzipFile(filename="", mode="wb", fileobj=handle, mtime=0, compresslevel=9) as gz:
            gz.write(raw.getvalue())


def git_commit() -> str | None:
    sha = os.environ.get("GITHUB_SHA")
    if sha:
        return sha
    done = run(["git", "rev-parse", "HEAD"], cwd=ROOT)
    return done.stdout.strip() if done.returncode == 0 else None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default="dist", help="output directory (default: dist)")
    parser.add_argument("--smoke-only", metavar="DIR", help="only smoke-test DIR/mjdi.mojoc (e.g. on another platform)")
    args = parser.parse_args(argv)
    mojo = mojo_command()

    version_run = run([*mojo, "--version"], cwd=ROOT)
    compiler, build = parse_mojo_version(version_run.stdout + version_run.stderr)
    manifest = json.loads((ROOT / "release" / "manifest.json").read_text(encoding="utf-8"))
    expected = manifest["target_compiler"]["version"]
    if compiler != expected:
        raise SystemExit(f"compiler {compiler} does not match release/manifest.json target_compiler {expected}")

    if args.smoke_only:
        mojoc = Path(args.smoke_only) / ARTIFACT
        if not mojoc.is_file():
            raise SystemExit(f"{mojoc} not found")
        smoke_test(mojo, mojoc)
        print(f"smoke OK: {mojoc} ({sha256_of(mojoc)}) runs {SMOKE_SOURCE.name} with Mojo {compiler} ({build})")
        return 0

    out_dir = ROOT / args.out
    version = manifest["version"]
    mojoc = precompile(mojo, out_dir)
    smoke_test(mojo, mojoc)

    info = build_info(version, compiler, build, mojoc, git_commit())
    license_path = ROOT / "LICENSE"
    members = {
        ARTIFACT: mojoc.read_bytes(),
        "BUILD-INFO.json": (json.dumps(info, indent=2) + "\n").encode(),
    }
    if license_path.is_file():
        members["LICENSE"] = license_path.read_bytes()
    tarball = out_dir / f"{PACKAGE}-{version}-mojo-{compiler}.tar.gz"
    make_tarball(tarball, members)

    lines = [f"{sha256_of(p)}  {p.name}" for p in (mojoc, tarball)]
    (out_dir / "SHA256SUMS-mojoc").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"built {mojoc} ({mojoc.stat().st_size / 1024:.0f} KiB) and {tarball.name}; smoke OK on Mojo {compiler} ({build})")
    for line in lines:
        print("  " + line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
