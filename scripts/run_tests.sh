#!/usr/bin/env bash
# mjdi test runner: unit tests, compile-fail tests, crash-expected tests,
# and the end-to-end example. Exits non-zero on any failure.
#
# Usage: scripts/run_tests.sh [mojo-binary]
set -u

MOJO="${1:-mojo}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

pass=0
fail=0

report() {
    if [ "$1" -eq 0 ]; then
        pass=$((pass + 1))
        echo "PASS $2"
    else
        fail=$((fail + 1))
        echo "FAIL $2"
    fi
}

echo "=== mjdi test runner ($( $MOJO --version 2>&1 | head -1)) ==="
echo

echo "--- unit tests ---"
for f in tests/test_*.mojo; do
    out=$($MOJO run -I . "$f" 2>&1)
    status=$?
    if [ $status -eq 0 ] && echo "$out" | grep -q "PASS"; then
        pass=$((pass + 1))
        echo "PASS $(basename "$f")"
    else
        fail=$((fail + 1))
        echo "FAIL $(basename "$f")"
        echo "$out" | head -8 | sed 's/^/    /'
    fi
    # Golden markers: some tests verify hook invocation by printing
    # markers; the count is part of the assertion.
    if [ "$(basename "$f")" = "test_lifecycle.mojo" ]; then
        markers=$(echo "$out" | grep -c "^pre-destruct:")
        if [ "$status" -eq 0 ] && [ "$markers" -ne 5 ]; then
            fail=$((fail + 1))
            echo "FAIL $(basename "$f") (expected exactly 5 pre-destruct markers, got $markers)"
        fi
    fi
done

echo
echo "--- compile-fail tests (must NOT compile; message must match) ---"
# Expectations are POSIX extended regexps matched against the compiler output.
declare -a CF_CASES=(
    "cf_missing_provider.mojo|no provider is registered"
    "cf_duplicate_registration.mojo|duplicate provider registration"
    "cf_circular_dependency.mojo|recursive reference"
    "cf_self_cycle.mojo|recursive reference"
    "cf_singleton_depends_on_scoped.mojo|invalid lifetime relationship"
    "cf_alias_missing_target.mojo|targets 'Unregistered', which is not registered"
    "cf_alias_cycle.mojo|cannot bind to"
    "cf_value_not_copyable.mojo|requires the provided type to conform to Copyable"
    "cf_not_injectable_class_provider.mojo|does not conform to the Injectable trait"
    "cf_set_value_non_value_provider.mojo|not registered as a value provider"
    "cf_alias_to_value_provider.mojo|cannot bind to"
    "cf_alias_target_alias.mojo|cannot bind to"
    "cf_cached_factory_not_copyable.mojo|requires the provided type to conform to Copyable"
    "cf_linear_duplicate.mojo|duplicate provider registration"
    "cf_linear_missing_annotation.mojo|does not carry the 'mjdi:linear' annotation"
    "cf_linear_resolve_non_linear.mojo|LinearService|no viable|no matching overload"
    "cf_linear_resolve_unannotated.mojo|to carry the 'mjdi:linear' annotation"
    "cf_linear_resolve_unregistered.mojo|no provider is registered for the linear service"
    "cf_lifecycle_missing_pre_destruct.mojo|pre_destruct|InjectableLifecycle"
    "cf_override_missing_target.mojo|cannot override the provider for"
    "cf_override_then_register_duplicate.mojo|duplicate provider registration"
    "cf_explain_unregistered.mojo|explain_resolution requires"
    "cf_linear_double_destroy.mojo|use of uninitialized value"
    "cf_reserved_key.mojo|key 'DefaultKey' is reserved"
    "cf_missing_qualified.mojo|no provider is registered for"
    "cf_duplicate_keyed.mojo|duplicate provider registration for"
    "cf_unkeyed_with_keyed_only.mojo|no provider is registered for dependency"
    "cf_assisted_resolve.mojo|registered as an assisted service"
    "cf_assisted_non_assisted.mojo|cannot be constructed with assisted"
    "cf_factory_dep_unregistered.mojo|declares a runtime dependency on"
    "cf_multi_not_copyable.mojo|multi-binding collection"
    "cf_keyed_cached_not_copyable.mojo|requires the provided type to conform to Copyable"
    "cf_bundle_collision.mojo|duplicate provider registration"
)
for case in "${CF_CASES[@]}"; do
    file="${case%%|*}"
    expected="${case#*|}"
    out=$($MOJO build -I . "tests/compile_fail/$file" -o /tmp/mjdi_cf_out 2>&1)
    status=$?
    rm -f /tmp/mjdi_cf_out
    if [ $status -ne 0 ] && echo "$out" | grep -qE "$expected"; then
        pass=$((pass + 1))
        echo "PASS $file (rejected: $(echo "$out" | grep -o 'constraint failed: mjdi[^"]*' | head -1 | cut -c1-80))"
    elif [ $status -eq 0 ]; then
        fail=$((fail + 1))
        echo "FAIL $file (compiled successfully but must be rejected)"
    else
        fail=$((fail + 1))
        echo "FAIL $file (failed for the wrong reason; expected '$expected')"
        echo "$out" | grep -E "constraint failed|error:" | head -3 | sed 's/^/    /'
    fi
done

echo
echo "--- crash-expected tests (must abort with the diagnostic) ---"
declare -a CRASH_CASES=(
    "crash_unresolved_inject.mojo|was never resolved"
    "crash_scoped_from_container.mojo|can only be resolved through a Scope"
    "crash_scoped_factory_from_container.mojo|can only be resolved through a Scope"
    "crash_assisted_unpopulated.mojo|Assisted"
)
for case in "${CRASH_CASES[@]}"; do
    file="${case%%|*}"
    expected="${case#*|}"
    out=$($MOJO run -I . "tests/crash_expected/$file" 2>&1)
    status=$?
    if [ $status -ne 0 ] && echo "$out" | grep -q "$expected"; then
        pass=$((pass + 1))
        echo "PASS $file (aborted with the expected diagnostic)"
    else
        fail=$((fail + 1))
        echo "FAIL $file"
        echo "$out" | head -4 | sed 's/^/    /'
    fi
done

# The abort diagnostic carries its stable ID (P0-06): the unresolved-Inject
# abort must print MJDI-A001 (strengthening of the first crash case).
out=$($MOJO run -I . tests/crash_expected/crash_unresolved_inject.mojo 2>&1)
if echo "$out" | grep -q "MJDI-A001"; then
    pass=$((pass + 1))
    echo "PASS MJDI-A001 abort diagnostic carries its stable ID"
else
    fail=$((fail + 1))
    echo "FAIL MJDI-A001 abort diagnostic is missing its stable ID"
fi

echo
echo "--- debug diagnostics (golden output; P0-03) ---"
out=$($MOJO run -I . tests/golden_debug_diagnostics.mojo 2>&1)
status=$?
if [ $status -eq 0 ] \
    && echo "$out" | grep -q "MJDI-D001" \
    && echo "$out" | grep -q "MJDI-D002" \
    && echo "$out" | grep -q "PASS golden_debug_diagnostics"; then
    pass=$((pass + 1))
    echo "PASS golden_debug_diagnostics (both destructor diagnostics printed)"
else
    fail=$((fail + 1))
    echo "FAIL golden_debug_diagnostics"
    echo "$out" | head -6 | sed 's/^/    /'
fi

echo
echo "--- composition-root templates (self-testing) ---"
declare -a TEMPLATE_CASES=(
    "standard_app"
    "cli_app"
    "service_app"
    "test_app"
)
for name in "${TEMPLATE_CASES[@]}"; do
    out=$($MOJO run -I . "templates/$name/app.mojo" 2>&1)
    status=$?
    if [ $status -eq 0 ] && echo "$out" | grep -q "PASS templates/$name"; then
        pass=$((pass + 1))
        echo "PASS templates/$name (self-test suite passed)"
    else
        fail=$((fail + 1))
        echo "FAIL templates/$name"
        echo "$out" | head -6 | sed 's/^/    /'
    fi
done

echo
echo "--- python tooling checks (graph diff, diagnostics catalog, api reference) ---"
out=$(python3 -m unittest discover -s tests/python -p "test_*.py" 2>&1)
status=$?
if [ $status -eq 0 ] && echo "$out" | grep -qE "^Ran [0-9]+ tests.*|^OK$"; then
    pass=$((pass + 1))
    echo "PASS python tooling checks ($(echo "$out" | grep -oE "Ran [0-9]+ tests" | head -1))"
else
    fail=$((fail + 1))
    echo "FAIL python tooling checks"
    echo "$out" | tail -5 | sed 's/^/    /'
fi

echo
echo "--- end-to-end example ---"
out=$($MOJO run -I . examples/e2e_example.mojo 2>&1)
status=$?
if [ $status -eq 0 ] && echo "$out" | grep -q "\[info\] User-42"; then
    pass=$((pass + 1))
    echo "PASS e2e_example.mojo (output: $(echo "$out" | head -1))"
else
    fail=$((fail + 1))
    echo "FAIL e2e_example.mojo"
    echo "$out" | head -6 | sed 's/^/    /'
fi

echo
echo "--- example applications (golden output) ---"
declare -a EXAMPLE_CASES=(
    "basic_wiring|Hello, Mojo!"
    "value_providers|db://prod (retries=3) | premium=on"
    "factory_providers|ok:users:1 | ok:orders:2 | ok:cache:1"
    "alias_bindings|r1 | r1 | plain:r2"
    "singleton_lifecycle|v1:charge-100 | v1:charge-250"
    "scoped_sessions|session[req-1] ready | session[req-2] ready | session[req-1] ready | session[req-3] ready"
    "custom_construction|attempts=5 delay=50 | attempts=3 delay=120"
    "layered_app|controller>valid;db:insert order-42"
    "transient_pipelines|stage:alpha#1 | stage:beta#2 | stage:gamma#1 | stage:a#1+stage:b#2"
    "mixed_providers_app|kinds=value,factory,class,class,class,class | scopes=transient,transient,singleton,transient,transient,scoped"
    "linear_resources|linear resources: txn committed twice, lease cleaned on error, lock released"
    "testing_patterns|PASS examples/testing_patterns"
    "keyed_providers|order:primary-rows | stats:analytics-rows"
    "plugin_pipeline|core->audit->metrics"
    "assisted_reports|t1:rows@postgres://prod"
    "scope_hierarchy|child resolves after parent close: cache"
    "bundled_modules|log | t0 | report"
)
for case in "${EXAMPLE_CASES[@]}"; do
    dir="${case%%|*}"
    expected="${case#*|}"
    out=$($MOJO run -I . "examples/$dir/app.mojo" 2>&1)
    status=$?
    if [ $status -eq 0 ] && echo "$out" | grep -qF "$expected"; then
        pass=$((pass + 1))
        echo "PASS examples/$dir (golden output matched)"
    else
        fail=$((fail + 1))
        echo "FAIL examples/$dir (expected: $expected)"
        echo "$out" | head -6 | sed 's/^/    /'
    fi
done

echo
echo "=== summary: $pass passed, $fail failed ==="
[ $fail -eq 0 ]
