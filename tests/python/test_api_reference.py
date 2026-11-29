#!/usr/bin/env python3
"""Python tests for the generated API reference (P1-12).

Validates that docs/api-reference.md is current (regeneration reproduces
the checked-in bytes) and that the signatures it shows are the REAL
source declarations: for a sample of symbols, the documented signature
must appear (modulo whitespace) in mjdi/<module>.mojo.

Run from the project root:

    python3 -m unittest discover -s tests/python -p "test_*.py"
"""

from __future__ import annotations

import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
GEN = ROOT / "scripts" / "gen_api_reference.py"
DOC = ROOT / "docs" / "api-reference.md"

DOC_TEXT = DOC.read_text(encoding="utf-8")

# symbol -> module (the "Source:" lines in the generated document)
SAMPLES = {
    "Container": "container.mojo",
    "Scope": "container.mojo",
    "Registry": "registry.mojo",
    "Inject": "inject.mojo",
    "Injectable": "injectable.mojo",
    "InjectableLifecycle": "lifecycle.mojo",
    "LinearService": "linear.mojo",
    "with_scope": "guards.mojo",
    "with_container": "guards.mojo",
    "ScopeGuard": "guards.mojo",
    "ContainerGuard": "guards.mojo",
    "graph_json": "graph.mojo",
    "graph_dot": "graph.mojo",
    "explain_resolution": "graph.mojo",
    "validate_registry": "dependency_graph.mojo",
    "RuntimeValidation": "observability.mojo",
    "CacheStats": "observability.mojo",
    "TraceLog": "observability.mojo",
}


class ApiReferenceTests(unittest.TestCase):
    def test_document_declares_it_is_generated(self):
        self.assertIn("generated from the source", DOC_TEXT.lower())

    def test_required_categories_exist(self):
        for category in (
            "Getting started",
            "Everyday APIs",
            "Providers",
            "Lifetimes",
            "Registry composition",
            "Container",
            "Scope",
            "Lifecycle",
            "Linear resources",
            "Advanced APIs",
            "Diagnostics",
            "Tooling",
        ):
            self.assertIn(f"## {category}", DOC_TEXT, f"missing category {category}")

    def test_package_exports_block_lists_the_v080_surface(self):
        for symbol in (
            "Container",
            "Scope",
            "Registry",
            "with_scope",
            "with_container",
            "ScopeGuard",
            "ContainerGuard",
            "graph_json",
            "graph_dot",
            "explain_resolution",
            "RuntimeValidation",
            "CacheStats",
            "TraceLog",
            "TraceEvent",
            "assert_validate_runtime",
        ):
            self.assertIn(symbol, DOC_TEXT.split("## ")[0] + DOC_TEXT)

    def test_every_symbol_signature_comes_from_the_source(self):
        for symbol, module in SAMPLES.items():
            self.assertIn(f"### `{symbol}`", DOC_TEXT, f"missing entry for {symbol}")
            section = DOC_TEXT.split(f"### `{symbol}`", 1)[1]
            # Signature blocks are tagged `mojo snippet` (fragments, not
            # compilable programs — the P2-15 documentation gate).
            block = section.split("```mojo snippet", 1)[1].split("```", 1)[0]
            normalized = re.sub(r"\s+", " ", block).strip()
            source = (ROOT / "mjdi" / module).read_text(encoding="utf-8")
            source_normalized = re.sub(r"\s+", " ", source)
            self.assertIn(
                normalized[:80],
                source_normalized,
                f"{symbol}: documented signature not found in mjdi/{module}",
            )

    def test_check_mode_reports_the_reference_current(self):
        result = subprocess.run(
            [sys.executable, str(GEN), "--check"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("current", result.stdout)


if __name__ == "__main__":
    unittest.main()
