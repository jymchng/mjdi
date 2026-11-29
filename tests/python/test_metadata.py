#!/usr/bin/env python3
"""Python tests for the canonical release metadata (P0-01).

Validates that `release/manifest.json`:

- is current (validate_metadata.py passes against every synced location),
- rejects an intentional mismatch (drift detection works — tested by
  temporarily perturbing a COPY of the metadata, never the repository),
- keeps the historical documentation versions intact.

Run from the project root:
    python3 -m unittest discover -s tests/python -p "test_*.py"
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
MANIFEST = ROOT / "release" / "manifest.json"
VALIDATOR = ROOT / "scripts" / "validate_metadata.py"

DATA = json.loads(MANIFEST.read_text(encoding="utf-8"))


class ManifestStructureTests(unittest.TestCase):
    def test_schema_marker(self):
        self.assertEqual(DATA.get("schema"), "mjdi.release/1")

    def test_version_fields_are_present(self):
        for field in ("version", "previous_version", "title", "released", "target_compiler", "doc_versions", "compiler_matrix"):
            self.assertIn(field, DATA, f"manifest missing {field}")

    def test_doc_versions_are_newest_first_and_unique(self):
        versions = [d["version"] for d in DATA["doc_versions"]]

        def semver(v: str) -> tuple:
            return tuple(int(part) for part in v.split("."))

        # Semantic ordering, not lexicographic: "0.10.0" sorts after
        # "0.9.0" numerically but before it as a string.
        self.assertEqual(versions, sorted(versions, key=semver, reverse=True))
        self.assertEqual(len(versions), len(set(versions)))
        self.assertEqual(DATA["doc_versions"][0]["version"], DATA["version"])
        self.assertIn(DATA["previous_version"], versions)

    def test_historical_doc_versions_are_present(self):
        """Historical documentation versions are never dropped (P0-01)."""
        versions = [d["version"] for d in DATA["doc_versions"]]
        for expected in ("0.7.0", "0.8.0"):
            self.assertIn(expected, versions)

    def test_compiler_target_is_recorded(self):
        compiler = DATA["target_compiler"]
        self.assertEqual(compiler["name"], "Mojo")
        self.assertRegex(compiler["build"], r"^[0-9a-f]{8}$")

    def test_matrix_tiers_are_valid(self):
        valid_tiers = {"verified", "ci-verified", "experimental", "unsupported", "untested"}
        for tier in DATA["compiler_matrix"]["tiers"]:
            self.assertIn(tier["tier"], valid_tiers, tier["platform"])
            self.assertTrue(tier["evidence"].strip(), tier["platform"])


class ValidatorExecutionTests(unittest.TestCase):
    def test_validator_passes_on_the_repository(self):
        result = subprocess.run(
            [sys.executable, str(VALIDATOR)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("consistent", result.stdout)

    def test_validator_detects_an_intentional_mismatch(self):
        """Drift detection works: a perturbed COPY of the manifest fails
        validation (the repository itself is never modified)."""
        with tempfile.TemporaryDirectory() as tmp:
            copy_root = Path(tmp)
            # Copy the minimal set the validator reads.
            (copy_root / "release").mkdir()
            shutil.copytree(ROOT / "website" / "src", copy_root / "website" / "src", dirs_exist_ok=True)
            shutil.copy(ROOT / "website" / "package.json", copy_root / "website" / "package.json")
            shutil.copytree(ROOT / "docs", copy_root / "docs", dirs_exist_ok=True)
            shutil.copy(ROOT / "README.md", copy_root / "README.md")
            (copy_root / "llms.txt").write_text("(stub)", encoding="utf-8")
            (copy_root / "llms-full.txt").write_text("(stub)", encoding="utf-8")
            shutil.copytree(ROOT / "diagnostics", copy_root / "diagnostics", dirs_exist_ok=True)
            manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
            manifest["version"] = "9.9.9"
            (copy_root / "release" / "manifest.json").write_text(
                json.dumps(manifest, indent=2), encoding="utf-8"
            )
            result = subprocess.run(
                [sys.executable, str(VALIDATOR), "--root", str(copy_root)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0,
                "the validator must fail when the manifest disagrees with the synced locations")
            combined = result.stdout + result.stderr
            self.assertIn("9.9.9", combined)
            self.assertIn("metadata problem", combined)

    def test_validator_detects_a_version_tag_mismatch(self):
        result = subprocess.run(
            [sys.executable, str(VALIDATOR), "--tag", "v0.0.1"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("release tag", result.stdout + result.stderr)

    def test_validator_accepts_the_matching_tag(self):
        result = subprocess.run(
            [sys.executable, str(VALIDATOR), "--tag", f"v{DATA['version']}"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
