#!/usr/bin/env python3
"""mjdi graph diff (P1-03): compare two `mjdi.graph/1` exports.

Compares two dependency-graph exports and reports the architectural drift
between them:

- added / removed services,
- added / removed dependencies (Inject edges),
- changed provider kinds,
- changed effective lifetimes,
- changed alias targets,
- changed dependency relationships (an edge's provider kind or lifetime),
- Copyable requirement increases (a node that was not copyable before and
  is copyable after — which is NOT a requirement increase... the tracked
  direction is a node BECOMING cached, i.e. lifetime singleton/scoped on
  a node that was transient before; the copyable flag is reported as
  metadata change).

Output formats: human-readable text (default), JSON (--format json), and
a summary (--summary). Exit codes are CI-friendly:

- 0: no differences found,
- 1: differences found (strict mode; the default),
- 2: usage or input error.

Options:

- --strict (default): any difference fails the build (exit 1).
- --warn: differences are reported as warnings; exit stays 0.
- --ignore CATEGORY[,CATEGORY...]: drop selected change categories from
  the comparison (services_added, services_removed, deps_added,
  deps_removed, provider_kind_changed, lifetime_changed,
  alias_target_changed, edge_changed, copyable_changed).
- --summary: print a one-line change count summary.
- --format text|json: the output format.

Example (CI guard against unintended architectural changes):

    python3 scripts/graph_diff.py tests/fixtures/graph_before.json \\
        tests/fixtures/graph_after.json --ignore services_added
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCHEMA = "mjdi.graph/1"

CATEGORIES = (
    "services_added",
    "services_removed",
    "deps_added",
    "deps_removed",
    "provider_kind_changed",
    "lifetime_changed",
    "alias_target_changed",
    "edge_changed",
    "copyable_changed",
)


def load_graph(path: str) -> tuple[dict, dict, dict]:
    """Returns (nodes, edges, raw) from a graph export."""
    try:
        raw = json.loads(Path(path).read_text(encoding="utf-8"))
    except OSError as exc:
        print(f"graph_diff: cannot read {path}: {exc}", file=sys.stderr)
        sys.exit(2)
    except json.JSONDecodeError as exc:
        print(f"graph_diff: {path} is not valid JSON: {exc}", file=sys.stderr)
        sys.exit(2)
    if raw.get("schema") != SCHEMA:
        print(
            f"graph_diff: {path}: expected schema {SCHEMA!r}, "
            f"got {raw.get('schema')!r}",
            file=sys.stderr,
        )
        sys.exit(2)
    nodes = {node["service"]: node for node in raw.get("nodes", [])}
    edges = {}
    for edge in raw.get("edges", []):
        key = (edge["consumer"], edge["dependency"], edge["relation"])
        edges[key] = edge
    return nodes, edges, raw


def diff_graphs(
    before_nodes: dict, before_edges: dict, after_nodes: dict, after_edges: dict
) -> dict[str, list[str]]:
    """Returns the change categories with human-readable entries."""
    changes: dict[str, list[str]] = {category: [] for category in CATEGORIES}

    before_services = set(before_nodes)
    after_services = set(after_nodes)
    for service in sorted(after_services - before_services):
        changes["services_added"].append(service)
    for service in sorted(before_services - after_services):
        changes["services_removed"].append(service)

    for service in sorted(before_services & after_services):
        before, after = before_nodes[service], after_nodes[service]
        if before.get("provider") != after.get("provider"):
            changes["provider_kind_changed"].append(
                f"{service}: {before.get('provider')} -> {after.get('provider')}"
            )
        if before.get("lifetime") != after.get("lifetime"):
            changes["lifetime_changed"].append(
                f"{service}: {before.get('lifetime')} -> {after.get('lifetime')}"
            )
        if before.get("alias_target") != after.get("alias_target"):
            changes["alias_target_changed"].append(
                f"{service}: {before.get('alias_target')} -> {after.get('alias_target')}"
            )
        if before.get("copyable") != after.get("copyable"):
            changes["copyable_changed"].append(
                f"{service}: {before.get('copyable')} -> {after.get('copyable')}"
            )

    before_keys = set(before_edges)
    after_keys = set(after_edges)
    for key in sorted(after_keys - before_keys):
        consumer, dependency, relation = key
        edge = after_edges[key]
        changes["deps_added"].append(
            f"{consumer} -> {dependency} ({relation}, {edge.get('lifetime')})"
        )
    for key in sorted(before_keys - after_keys):
        consumer, dependency, relation = key
        changes["deps_removed"].append(f"{consumer} -> {dependency} ({relation})")

    for key in sorted(before_keys & after_keys):
        before, after = before_edges[key], after_edges[key]
        parts = []
        if before.get("provider") != after.get("provider"):
            parts.append(f"provider {before.get('provider')} -> {after.get('provider')}")
        if before.get("lifetime") != after.get("lifetime"):
            parts.append(f"lifetime {before.get('lifetime')} -> {after.get('lifetime')}")
        if before.get("provided") != after.get("provided"):
            parts.append(f"provided {before.get('provided')} -> {after.get('provided')}")
        if parts:
            consumer, dependency, relation = key
            changes["edge_changed"].append(
                f"{consumer} -> {dependency} ({relation}): " + "; ".join(parts)
            )

    return changes


def format_text(changes: dict[str, list[str]]) -> str:
    lines = ["mjdi graph diff"]
    total = 0
    for category in CATEGORIES:
        entries = changes.get(category, [])
        if not entries:
            continue
        total += len(entries)
        lines.append("")
        lines.append(f"{category} ({len(entries)}):")
        for entry in entries:
            lines.append(f"  - {entry}")
    if total == 0:
        lines.append("")
        lines.append("no differences found")
    return "\n".join(lines)


def format_json(changes: dict[str, list[str]]) -> str:
    payload = {
        "schema": f"{SCHEMA}/diff",
        "total_changes": sum(len(v) for v in changes.values()),
        "changes": {category: entries for category, entries in changes.items()},
    }
    return json.dumps(payload, indent=2)


def summary_line(changes: dict[str, list[str]]) -> str:
    parts = []
    for category in CATEGORIES:
        count = len(changes.get(category, []))
        if count:
            parts.append(f"{category}={count}")
    if not parts:
        return "graph diff: no differences"
    return "graph diff: " + ", ".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="graph_diff",
        description="Compare two mjdi graph exports and report the architectural drift.",
    )
    parser.add_argument("before", help="path to the 'before' graph JSON export")
    parser.add_argument("after", help="path to the 'after' graph JSON export")
    parser.add_argument(
        "--format",
        choices=("text", "json"),
        default="text",
        help="output format (default: text)",
    )
    parser.add_argument(
        "--warn",
        action="store_true",
        help="warning mode: report differences but exit 0",
    )
    parser.add_argument(
        "--ignore",
        default="",
        help="comma-separated change categories to ignore",
    )
    parser.add_argument(
        "--summary",
        action="store_true",
        help="append a one-line change-count summary",
    )
    args = parser.parse_args()

    ignored = {item.strip() for item in args.ignore.split(",") if item.strip()}
    unknown = ignored - set(CATEGORIES)
    if unknown:
        print(
            f"graph_diff: unknown ignore categories: {', '.join(sorted(unknown))} "
            f"(valid: {', '.join(CATEGORIES)})",
            file=sys.stderr,
        )
        return 2

    before_nodes, before_edges, _ = load_graph(args.before)
    after_nodes, after_edges, _ = load_graph(args.after)
    changes = diff_graphs(before_nodes, before_edges, after_nodes, after_edges)
    for category in ignored:
        changes[category] = []

    total = sum(len(entries) for entries in changes.values())

    if args.format == "json":
        print(format_json(changes))
    else:
        print(format_text(changes))
        if args.summary:
            print(summary_line(changes))

    if total == 0:
        return 0
    if args.warn:
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
