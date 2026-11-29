#!/usr/bin/env python3
"""Python tests for scripts/build_mojoc.py and the checksum helpers of scripts/make_release.py.

Run from the project root:

    python3 -m unittest discover -s tests/python -p "test_*.py"

The compiler is replaced by a tiny fake (a shell script that honours `--version`, `precompile` and
`run`), so these tests prove the SCRIPT's logic on any machine: file naming, the smoke test's
refusal to pass on a wrongly named or non-working artifact, tarball determinism, and checksums. That
the real `mojo precompile` output really imports is proved by running the script with the real
compiler (the CI `precompile` job and the release workflow do exactly that).
"""

from __future__ import annotations

import gzip
import hashlib
import importlib.util
import io
import json
import os
import stat
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent.parent


def load_script(name: str):
    """Import scripts/<name>.py by path. Putting scripts/ on sys.path would shadow
    tests/python/test_inventory.py with scripts/test_inventory.py during test discovery."""
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / f"{name}.py")
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


build_mojoc = load_script("build_mojoc")
make_release = load_script("make_release")

MANIFEST = json.loads((ROOT / "release" / "manifest.json").read_text(encoding="utf-8"))
COMPILER = MANIFEST["target_compiler"]["version"]
BUILD = MANIFEST["target_compiler"]["build"]


def fake_mojo(directory: Path, *, run_output: str = "[info] User-42", compiler: str = COMPILER) -> str:
    """A fake `mojo`: precompile writes the -o path; run needs lib/mjdi.mojoc next to the app."""
    script = directory / "mojo"
    script.write_text(
        "#!/usr/bin/env bash\n"
        f'case "$1" in\n'
        f'  --version) echo "Mojo {compiler} ({BUILD})" ;;\n'
        f'  precompile) printf "fake-package-bytes" > "$4" ;;\n'
        f"  run)\n"
        f'    if [ -f lib/mjdi.mojoc ]; then echo "{run_output}"; '
        f'    else echo "unable to locate module mjdi" >&2; exit 1; fi ;;\n'
        f"esac\n",
        encoding="utf-8",
    )
    script.chmod(script.stat().st_mode | stat.S_IXUSR)
    return str(script)


class VersionParsingTest(unittest.TestCase):
    def test_parses_version_and_build(self) -> None:
        self.assertEqual(build_mojoc.parse_mojo_version("Mojo 1.2.0 (2016d0cd)"), ("1.2.0", "2016d0cd"))
        self.assertEqual(build_mojoc.parse_mojo_version("noise\nMojo 2.0.1 (abc123)\n"), ("2.0.1", "abc123"))

    def test_rejects_garbage(self) -> None:
        with self.assertRaises(SystemExit):
            build_mojoc.parse_mojo_version("command not found")


class SmokeTestTest(unittest.TestCase):
    def test_passes_with_a_correctly_named_working_artifact(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            mojoc = tmp_path / "mjdi.mojoc"
            mojoc.write_bytes(b"x")
            out = build_mojoc.smoke_test([fake_mojo(tmp_path)], mojoc)
            self.assertIn("[info] User-42", out)

    def test_refuses_a_versioned_file_name(self) -> None:
        """The import name is the file name: mjdi-0.10.0.mojoc would import as 'mjdi-0.10.0'."""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            wrong = tmp_path / "mjdi-0.10.0.mojoc"
            wrong.write_bytes(b"x")
            with self.assertRaises(SystemExit) as ctx:
                build_mojoc.smoke_test([fake_mojo(tmp_path)], wrong)
            self.assertIn("must be named mjdi.mojoc", str(ctx.exception))

    def test_fails_when_the_example_output_is_wrong(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            mojoc = tmp_path / "mjdi.mojoc"
            mojoc.write_bytes(b"x")
            with self.assertRaises(SystemExit):
                build_mojoc.smoke_test([fake_mojo(tmp_path, run_output="something else")], mojoc)

    def test_the_source_tree_is_not_on_the_import_path(self) -> None:
        """The smoke run happens in an empty temp directory holding only lib/mjdi.mojoc."""
        seen: list[Path] = []
        real_run = build_mojoc.run

        def spy(cmd, **kwargs):
            if "run" in cmd:
                seen.append(Path(kwargs["cwd"]))
                self.assertNotEqual(Path(kwargs["cwd"]).resolve(), ROOT)
                self.assertEqual(sorted(p.name for p in Path(kwargs["cwd"]).iterdir()), ["app.mojo", "lib"])
            return real_run(cmd, **kwargs)

        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(build_mojoc, "run", spy):
            tmp_path = Path(tmp)
            mojoc = tmp_path / "mjdi.mojoc"
            mojoc.write_bytes(b"x")
            build_mojoc.smoke_test([fake_mojo(tmp_path)], mojoc)
        self.assertEqual(len(seen), 1)


class TarballTest(unittest.TestCase):
    MEMBERS = {"mjdi.mojoc": b"binary", "LICENSE": b"MIT", "BUILD-INFO.json": b"{}"}

    def test_is_deterministic_and_normalised(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp) / "a.tar.gz", Path(tmp) / "b.tar.gz"
            build_mojoc.make_tarball(a, self.MEMBERS)
            build_mojoc.make_tarball(b, dict(reversed(list(self.MEMBERS.items()))))
            self.assertEqual(a.read_bytes(), b.read_bytes(), "member order / time must not change the bytes")
            with tarfile.open(a) as tar:
                names = tar.getnames()
                self.assertEqual(names, sorted(self.MEMBERS))
                for info in tar.getmembers():
                    self.assertEqual((info.mtime, info.uid, info.gid, info.mode), (0, 0, 0, 0o644))
            raw = a.read_bytes()
            self.assertEqual(raw[:2], b"\x1f\x8b")
            self.assertEqual(raw[4:8], b"\x00\x00\x00\x00", "gzip header must carry no timestamp")
            self.assertTrue(gzip.decompress(raw))

    def test_build_info_describes_the_artifact(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            mojoc = Path(tmp) / "mjdi.mojoc"
            mojoc.write_bytes(b"abc")
            info = build_mojoc.build_info("0.10.0", COMPILER, BUILD, mojoc, "deadbeef")
        self.assertEqual(info["file"], "mjdi.mojoc")
        self.assertEqual(info["import_name"], "mjdi")
        self.assertEqual(info["sha256"], hashlib.sha256(b"abc").hexdigest())
        self.assertEqual(info["compiler"], {"name": "Mojo", "version": COMPILER, "build": BUILD})
        self.assertEqual(info["source_commit"], "deadbeef")
        self.assertIn("-I lib", info["usage"])


class EndToEndTest(unittest.TestCase):
    def run_main(self, tmp_path: Path, compiler: str = COMPILER) -> Path:
        out = tmp_path / "out"
        env = {"MOJO": fake_mojo(tmp_path, compiler=compiler)}
        with mock.patch.dict(os.environ, env):
            # `--out` is resolved against ROOT; use an absolute path outside the repository.
            build_mojoc.main(["--out", os.path.relpath(out, ROOT)])
        return out

    def test_builds_three_files_with_matching_checksums(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = self.run_main(Path(tmp))
            tarball = out / f"mjdi-{MANIFEST['version']}-mojo-{COMPILER}.tar.gz"
            self.assertEqual(sorted(p.name for p in out.iterdir()), sorted(["mjdi.mojoc", tarball.name, "SHA256SUMS-mojoc"]))
            sums = dict(
                reversed(line.split("  ", 1)) for line in (out / "SHA256SUMS-mojoc").read_text().splitlines()
            )
            for name, digest in sums.items():
                self.assertEqual(hashlib.sha256((out / name).read_bytes()).hexdigest(), digest, name)
            with tarfile.open(tarball) as tar:
                payload = tar.extractfile("mjdi.mojoc")
                assert payload is not None
                self.assertEqual(payload.read(), (out / "mjdi.mojoc").read_bytes())
                info = json.loads(tar.extractfile("BUILD-INFO.json").read())  # type: ignore[union-attr]
                self.assertEqual(info["version"], MANIFEST["version"])

    def test_refuses_a_compiler_that_is_not_the_manifest_target(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit) as ctx:
                self.run_main(Path(tmp), compiler="9.9.9")
            self.assertIn("does not match release/manifest.json", str(ctx.exception))


class ChecksumHelpersTest(unittest.TestCase):
    def test_lines_use_sha256sum_format_and_keep_order(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            first, second = Path(tmp) / "a.bin", Path(tmp) / "b.bin"
            first.write_bytes(b"one")
            second.write_bytes(b"two")
            lines = make_release.checksum_lines([second, first])
        self.assertEqual(
            lines,
            [f"{hashlib.sha256(b'two').hexdigest()}  b.bin", f"{hashlib.sha256(b'one').hexdigest()}  a.bin"],
        )

    def test_duplicate_names_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp) / "x" / "f", Path(tmp) / "y" / "f"
            for p in (a, b):
                p.parent.mkdir()
                p.write_bytes(b"1")
            with self.assertRaises(SystemExit):
                make_release.checksum_lines([a, b])

    def test_include_copies_foreign_files_and_rejects_missing_ones(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "dist"
            out.mkdir()
            src = Path(tmp) / "elsewhere" / "mjdi.mojoc"
            src.parent.mkdir()
            src.write_bytes(b"pkg")
            staged = make_release.stage_includes([str(src)], out)
            self.assertEqual(staged, [out / "mjdi.mojoc"])
            self.assertEqual((out / "mjdi.mojoc").read_bytes(), b"pkg")
            with self.assertRaises(SystemExit):
                make_release.stage_includes([str(Path(tmp) / "missing")], out)


if __name__ == "__main__":
    unittest.main()
