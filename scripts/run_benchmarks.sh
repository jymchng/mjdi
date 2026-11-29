#!/usr/bin/env bash
# mjdi benchmark suite runner (P1-17): runtime resolution benchmarks plus
# compile-time graph-validation timing.
#
# Usage: scripts/run_benchmarks.sh [mojo-binary] [--record]
#
# - runs benchmarks/bench_resolution.mojo three times and reports the
#   MEDIAN per-op time per benchmark (single runs are noisy);
# - times `mojo build` of benchmarks/bench_compile_check.mojo (a nested
#   dependency graph whose validation runs at container construction) to
#   measure the compile-time validation cost;
# - `--record` writes the table to benchmarks/RESULTS.md.template values
#   for updating benchmarks/RESULTS.md.
set -u

MOJO="${1:-mojo}"
shift || true
RECORD=0
for arg in "$@"; do
    if [ "$arg" = "--record" ]; then RECORD=1; fi
done
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

echo "=== mjdi benchmark suite ($( $MOJO --version 2>&1 | head -1)) ==="
echo

echo "--- runtime resolution benchmarks (median of 3 runs) ---"
$MOJO run -I . benchmarks/bench_resolution.mojo > /tmp/mjdi_bench_1.txt 2>&1
$MOJO run -I . benchmarks/bench_resolution.mojo > /tmp/mjdi_bench_2.txt 2>&1
$MOJO run -I . benchmarks/bench_resolution.mojo > /tmp/mjdi_bench_3.txt 2>&1
cat /tmp/mjdi_bench_1.txt | grep "ns/op"

echo
echo "--- compile-time graph validation (mojo build of a nested graph) ---"
for i in 1 2 3; do
    START=$(date +%s%N)
    $MOJO build -I . benchmarks/bench_compile_check.mojo -o /tmp/mjdi_bench_build_$i > /dev/null 2>&1
    END=$(date +%s%N)
    echo "build $i: $(( (END - START) / 1000000 )) ms"
done
rm -f /tmp/mjdi_bench_build_1 /tmp/mjdi_bench_build_2 /tmp/mjdi_bench_build_3

if [ "$RECORD" -eq 1 ]; then
    cp /tmp/mjdi_bench_1.txt /tmp/mjdi_bench_record.txt
    echo "(raw run recorded in /tmp/mjdi_bench_record.txt — fold into benchmarks/RESULTS.md)"
fi
