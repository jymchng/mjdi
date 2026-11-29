#!/usr/bin/env python3
"""Generate the playground artifacts from real toolchain output (P2-13).

The documentation playground serves **precomputed, verified** output —
it never compiles or executes anything on the server. This script is
the release-time generator: it runs the real toolchain and freezes the
results into ``website/public/graph-fixtures/playground/artifacts.json``.

Per playground preset (mirroring an example application):

- ``graph`` / ``dot``  — the deterministic ``mjdi.graph/1`` export and the
  Graphviz DOT of the preset registry, from ``tools/playground_export.mojo``
  (same registrations and service shapes as the example).
- ``output``           — the example's printed output, captured by running
  ``examples/<name>/app.mojo`` on the real toolchain (the same output the
  runner's golden check pins).
- ``validation``       — a compile-fail demonstration: the fixture source,
  the pinned expected-fragment from ``scripts/run_tests.sh``, and the real
  compiler's rejection captured here.

Provenance is recorded in the artifact (mjdi version, compiler version,
generator, generation date). Rerun at release time:
``python3 scripts/export_playground_artifacts.py``.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOJO = ROOT / ".pixi" / "envs" / "default" / "bin" / "mojo"
ENV = {"PATH": f"{MOJO.parent}:{__import__('os').environ['PATH']}",
       "MODULAR_HOME": str(ROOT / ".pixi/envs/default/share/max"),
       "CONDA_PREFIX": str(ROOT / ".pixi/envs/default")}
PRESETS = ["basic_wiring", "keyed_providers", "scope_hierarchy", "assisted_reports"]

# Validation demo per preset: (fixture, runner-pinned fragment line prefix)
VALIDATIONS = {
    "basic_wiring": "cf_missing_provider.mojo",
    "keyed_providers": "cf_duplicate_keyed.mojo",
    "scope_hierarchy": "cf_singleton_depends_on_scoped.mojo",
    "assisted_reports": "cf_assisted_resolve.mojo",
}


def run(cmd: list[str], timeout: int = 240) -> str:
    proc = subprocess.run(cmd, capture_output=True, text=True, cwd=ROOT,
                          env=ENV, timeout=timeout)
    return proc.stdout + proc.stderr


def pinned_fragment(fixture: str) -> str:
    text = (ROOT / "scripts" / "run_tests.sh").read_text()
    match = re.search(rf'"{re.escape(fixture)}\|([^"]+)"', text)
    if not match:
        raise SystemExit(f"fixture {fixture} is not pinned in scripts/run_tests.sh")
    return match.group(1)


def main() -> int:
    if not MOJO.exists():
        print("pixi toolchain not built — run `pixi install -e default` first")
        return 2
    mojo_version = run([str(MOJO), "--version"]).strip()
    manifest = json.loads((ROOT / "release" / "manifest.json").read_text())

    artifacts: dict[str, dict] = {}
    for preset in PRESETS:
        graph = run([str(MOJO), "run", "-I", ".",
                     "tools/playground_export.mojo", preset, "json"])
        dot = run([str(MOJO), "run", "-I", ".",
                   "tools/playground_export.mojo", preset, "dot"])
        if not graph.lstrip().startswith("{"):
            print(f"FAIL {preset}: graph export did not produce JSON:\n{graph[:400]}")
            return 1
        if not dot.lstrip().startswith(("digraph", "graph")):
            print(f"FAIL {preset}: dot export did not produce DOT:\n{dot[:400]}")
            return 1

        example_out = run([str(MOJO), "run", "-I", ".",
                           f"examples/{preset}/app.mojo"])
        if example_out.strip().endswith(("error:", "error")):
            print(f"FAIL {preset}: example run produced an error:\n{example_out[:400]}")
            return 1

        fixture = VALIDATIONS[preset]
        fixture_src = (ROOT / "tests" / "compile_fail" / fixture).read_text()
        expected = pinned_fragment(fixture)
        compile_out = run([str(MOJO), "build", "-I", ".",
                           f"tests/compile_fail/{fixture}",
                           "-o", str(Path("/tmp/mjdi_playground_cf"))])
        if compile_out.strip() or Path("/tmp/mjdi_playground_cf").exists():
            Path("/tmp/mjdi_playground_cf").unlink(missing_ok=True)
        if expected not in compile_out:
            print(f"FAIL {preset}: compiler output lacks the pinned fragment "
                  f"'{expected}':\n{compile_out[:400]}")
            return 1
        rejected_lines = [ln for ln in compile_out.splitlines()
                          if "constraint failed" in ln or "error:" in ln][:4]

        artifacts[preset] = {
            "example": f"examples/{preset}/app.mojo",
            "graph": json.loads(graph),
            "dot": dot.strip(),
            "output": example_out.strip(),
            "validation": {
                "fixture": f"tests/compile_fail/{fixture}",
                "code": fixture_src,
                "expected_fragment": expected,
                "compiler_rejection": "\n".join(rejected_lines),
            },
        }
        print(f"ok {preset}: graph {len(artifacts[preset]['graph']['nodes'])} nodes, "
              f"{len(artifacts[preset]['graph']['edges'])} edges, output "
              f"{len(example_out.strip().splitlines())} lines")

    artifact = {
        "schema": "mjdi.playground/1",
        "generator": "scripts/export_playground_artifacts.py",
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "provenance": {
            "mjdi_version": manifest["version"],
            "mojo_version": mojo_version,
            "note": (
                "All graph exports, outputs and compiler rejections above were "
                "produced by the real toolchain at release time and frozen into "
                "this artifact. The playground never compiles or executes code "
                "on the server."
            ),
        },
        "presets": artifacts,
    }
    out = ROOT / "website" / "public" / "graph-fixtures" / "playground" / "artifacts.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(artifact, indent=2) + "\n")
    print(f"wrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
