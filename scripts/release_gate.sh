#!/usr/bin/env bash
# The mjdi release gate (P0-01/P0-02/P0-07 integration): the complete
# verification set a release passes. Exits non-zero on any failure.
#
# Usage: scripts/release_gate.sh [mojo-binary]
set -u

MOJO="${1:-mojo}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"
step=0
fail=0

report() {
    step=$((step + 1))
    if [ "$1" -eq 0 ]; then
        echo "GATE-OK  [$step] $2"
    else
        fail=$((fail + 1))
        echo "GATE-FAIL [$step] $2"
    fi
}

echo "=== mjdi release gate ==="
echo

# 1. Toolchain identity.
if command -v "$MOJO" > /dev/null 2>&1; then
    version_output=$($MOJO --version 2>&1 | head -1)
    echo "toolchain: $version_output"
    report 0 "toolchain prints a version"
else
    report 1 "toolchain prints a version (binary '$MOJO' not found)"
fi

# 2. Release metadata (P0-01).
python3 scripts/validate_metadata.py > /tmp/mjdi_gate_meta.txt 2>&1
report $? "release metadata consistent (P0-01)"
tail -1 /tmp/mjdi_gate_meta.txt | sed 's/^/    /'

# 3. Authoritative test inventory (P0-07).
python3 scripts/test_inventory.py --check > /tmp/mjdi_gate_inv.txt 2>&1
report $? "test inventory current (P0-07)"
tail -1 /tmp/mjdi_gate_inv.txt | sed 's/^/    /'

# 4. Diagnostic catalog (P0-06).
python3 scripts/gen_diagnostics.py --check > /tmp/mjdi_gate_diag.txt 2>&1
report $? "diagnostic catalog current with pinned IDs (P0-06)"
tail -1 /tmp/mjdi_gate_diag.txt | sed 's/^/    /'

# 5. Generated API reference.
python3 scripts/gen_api_reference.py --check > /tmp/mjdi_gate_api.txt 2>&1
report $? "generated API reference current"

# 6. The authoritative suite (P0-07 inventory).
bash scripts/run_tests.sh "$MOJO" > /tmp/mjdi_gate_suite.txt 2>&1
suite_status=$?
report $suite_status "full suite (scripts/run_tests.sh)"
grep "=== summary" /tmp/mjdi_gate_suite.txt | sed 's/^/    /'

# 7. Coverage gates.
python3 scripts/coverage_report.py > /tmp/mjdi_gate_cov.txt 2>&1
report $? "library API-surface coverage >= 95%"
grep "API-surface coverage" /tmp/mjdi_gate_cov.txt | sed 's/^/    /'
python3 scripts/example_coverage.py > /tmp/mjdi_gate_cov2.txt 2>&1
report $? "example API-surface coverage >= 95%"
grep "API-surface coverage" /tmp/mjdi_gate_cov2.txt | sed 's/^/    /'

# 8. Generated-file drift (graph fixtures): the export itself must succeed,
#    then the checked-in fixtures must match it byte-for-byte.
if command -v git > /dev/null 2>&1 && [ -d .git ]; then
    bash scripts/export_graph_fixtures.sh "$MOJO" > /tmp/mjdi_gate_fixtures.txt 2>&1
    export_status=$?
    if [ $export_status -ne 0 ]; then
        report $export_status "graph fixture export succeeds"
        tail -3 /tmp/mjdi_gate_fixtures.txt | sed 's/^/    /'
    else
        report 0 "graph fixture export succeeds"
        git diff --exit-code -- tests/fixtures website/public/graph-fixtures > /dev/null 2>&1
        report $? "graph fixtures show no drift"
    fi
else
    echo "    (no git metadata; fixture drift gate deferred to CI)"
fi

echo
if [ $fail -eq 0 ]; then
    echo "=== release gate: $step steps passed ==="
    exit 0
fi
echo "=== release gate: $fail of $step steps FAILED ==="
exit 1
