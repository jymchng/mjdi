"""Tests for the P2-14 MCP tool logic.

The MCP tools' pure logic lives in ``website/src/lib/mcp-tools.ts`` and is
exercised by the bun suite ``website/tests/mcp-tools.test.ts`` (24 tests).
This module integrates that suite into the Python tooling gate: it runs
``bun test`` when bun is available (the website's own runtime, present in
the website CI job and in the release environment) and fails loudly when
the bun suite fails. When bun is unavailable the test is skipped with an
explicit reason — never silently.

Additionally, the module verifies the TypeScript source contract: every
tool the route exposes is documented, and the graph size cap matches the
documented limit.
"""

from __future__ import annotations

import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
WEBSITE = ROOT / "website"
ROUTE = WEBSITE / "src" / "app" / "api" / "mcp" / "route.ts"
LIB = WEBSITE / "src" / "lib" / "mcp-tools.ts"
SECURITY_DOC = ROOT / "docs" / "security-posture.md"


class McpToolLibraryTests(unittest.TestCase):
    """The bun test suite is the execution gate for the MCP tool logic."""

    def test_bun_suite_passes(self):
        bun = shutil.which("bun")
        if bun is None:
            self.skipTest(
                "bun is not installed on this host — the MCP tool logic is "
                "exercised by website/tests/mcp-tools.test.ts via `bun test` "
                "(run in the website CI job and in the release environment)"
            )
        result = subprocess.run(
            [bun, "test"],
            capture_output=True,
            text=True,
            cwd=WEBSITE,
            timeout=180,
        )
        output = result.stdout + result.stderr
        self.assertEqual(
            result.returncode,
            0,
            f"bun test failed ({result.returncode}):\n{output[-2000:]}",
        )
        match = re.search(r"(\d+) pass", output)
        self.assertIsNotNone(match, f"bun test did not report a pass count:\n{output}")
        self.assertGreaterEqual(
            int(match.group(1)),
            24,
            "the MCP tool suite lost coverage — expected at least 24 tests",
        )


class McpToolSourceContractTests(unittest.TestCase):
    """The TypeScript sources must expose exactly the documented tools."""

    TOOLS = [
        "list_doc_versions", "list_docs", "get_doc", "search_docs",
        "get_quickstart", "get_api_reference", "get_changelog",
        "list_examples", "get_example",
        "diagnostics_lookup", "symbol_lookup", "example_search",
        "release_notes_lookup", "graph_validate",
    ]

    def test_every_tool_is_registered_with_an_input_schema(self):
        source = ROUTE.read_text(encoding="utf-8")
        for tool in self.TOOLS:
            self.assertIn(f'name: "{tool}"', source, f"tool {tool} is not registered in route.ts")
        self.assertEqual(
            len(re.findall(r'name: "(\w+)"', source)) >= len(self.TOOLS),
            True,
        )

    def test_every_tool_schema_is_closed(self):
        """additionalProperties: false on every tool input (input validation)."""
        source = ROUTE.read_text(encoding="utf-8")
        schemas = re.findall(
            r'name: "(\w+)".*?inputSchema: (\{.*?\})(?=,\s*handler)',
            source,
            re.S,
        )
        self.assertGreaterEqual(len(schemas), len(self.TOOLS))
        for name, schema in schemas:
            self.assertIn(
                "additionalProperties: false", schema,
                f"tool {name} does not close its input schema",
            )

    def test_read_only_posture_is_stated_per_new_tool(self):
        source = ROUTE.read_text(encoding="utf-8")
        for tool in ("diagnostics_lookup", "symbol_lookup", "example_search",
                     "release_notes_lookup", "graph_validate"):
            section = re.search(rf'name: "{tool}".*?handler:', source, re.S)
            self.assertIsNotNone(section, tool)
            self.assertIn(
                "Read-only", section.group(0),
                f"tool {tool} does not state its read-only posture",
            )

    def test_graph_size_cap_matches_the_documented_limit(self):
        lib = LIB.read_text(encoding="utf-8")
        declared = re.search(r"GRAPH_MAX_BYTES = (\d+) \* (\d+)", lib)
        self.assertIsNotNone(declared, "GRAPH_MAX_BYTES is not defined")
        limit = int(declared.group(1)) * int(declared.group(2))
        self.assertEqual(limit, 256 * 1024, "graph cap drifted from 256 KiB")
        doc = SECURITY_DOC.read_text(encoding="utf-8")
        self.assertIn("256 KiB", doc, "security-posture.md must document the graph cap")


if __name__ == "__main__":
    unittest.main()
