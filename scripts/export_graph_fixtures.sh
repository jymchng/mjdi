#!/usr/bin/env bash
# Regenerates the checked-in graph fixtures from the REAL mjdi export
# (tools/graph_export.mojo) — the same bytes `graph_json` produces for the
# showcase/before/after registries. CI re-runs this script and fails when
# the checked-in fixtures drift from the library's export.
#
# Usage: scripts/export_graph_fixtures.sh [mojo-binary]
set -u

MOJO="${1:-mojo}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

mkdir -p tests/fixtures website/public/graph-fixtures

run() {
    local out
    out=$($MOJO run -I . "tools/graph_export.mojo" "$1" "$2" 2>/dev/null)
    if [ -z "$out" ]; then
        echo "export_graph_fixtures: export '$1' produced no output" >&2
        exit 1
    fi
    printf '%s\n' "$out" > "$3"
}

run showcase json tests/fixtures/graph_showcase.json
run showcase dot tests/fixtures/graph_showcase.dot
run before json tests/fixtures/graph_before.json
run after json tests/fixtures/graph_after.json

# The website graph viewer consumes the same real exports.
cp tests/fixtures/graph_showcase.json website/public/graph-fixtures/showcase.json
cp tests/fixtures/graph_before.json website/public/graph-fixtures/before.json
cp tests/fixtures/graph_after.json website/public/graph-fixtures/after.json

echo "graph fixtures regenerated:"
ls -l tests/fixtures/graph_*.json tests/fixtures/graph_*.dot | awk '{print "  " $NF " (" $5 " bytes)"}'
