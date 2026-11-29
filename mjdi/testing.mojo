# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Test helpers (P1-08) — assertion utilities for testing mjdi applications.
#
# Compile-time-first DI makes most test setup a *registry* problem: build a
# production registry, then produce a test registry with `override*` /
# `override_value` / `override_factory` (P1-09) replacing selected
# providers, and open a test container from it. No production registration
# code is duplicated — the test registry is derived from the production
# one by composition.
#
# This module provides the assertion utilities that keep such tests tight
# and readable:
#
# - `assert_missing_values` / `assert_value_inventory` — the value-provider
#   inventory checks (use them to pin which runtime values a test supplies).
# - `assert_validate_runtime` — the structured startup-validation check.
# - `assert_resolve_fails_with` — expect a resolution to raise a specific
#   mjdi diagnostic (missing values, factory failures, re-entrancy).
# - `assert_trace_count` / `assert_trace_last` — pin lifecycle traces of
#   traced containers (construction order, cache behavior, cleanup).
# - `assert_stats_line` — pin cache-statistics fragments (hits/misses/
#   constructions/...).
#
# See `docs/testing.md` for the full testing guide (test containers, test
# registries, overrides, scope isolation with `with_scope`, and the
# singleton/transient/scoped/lifecycle testing patterns) and
# `examples/testing_patterns` for runnable, tested examples of each
# pattern.
#

from .container import Container, Scope
from .observability import RuntimeValidation
from .registry import ProviderChain, RuntimeChain


def assert_missing_values[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts the container's missing-value report equals `expected`.

    `expected` is the exact `missing_values()` string — typically
    `"missing runtime values (1):\n  Config: MISSING\n"`. Empty string
    means every value is supplied. The check never constructs services or
    runs factories.
    """
    var got = container.missing_values()
    if got != expected:
        raise Error(
            String("mjdi test: missing-value report mismatch\n")
            + String("  expected:\n")
            + expected
            + String("\n  actual:\n")
            + got
        )


def assert_value_inventory[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts the value-provider inventory equals `expected` exactly."""
    var got = container.value_inventory()
    if got != expected:
        raise Error(
            String("mjdi test: value inventory mismatch\n")
            + String("  expected:\n")
            + expected
            + String("\n  actual:\n")
            + got
        )


def assert_validate_runtime[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected_valid: Bool,
) raises:
    """Asserts `validate_runtime()` reports the expected verdict, embedding
    the actual report in the failure message."""
    var result = container.validate_runtime()
    if result.valid != expected_valid:
        raise Error(
            String("mjdi test: validate_runtime expected ")
            + String(expected_valid)
            + String(" but got ")
            + String(result.valid)
            + String("\n")
            + result.format()
        )


def assert_resolve_fails_with[
    T: Movable & Deinitable,
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts resolving `T` raises an error containing `expected`.

    Use it to test runtime failure paths precisely: missing values
    (`value_not_provided`), factory failures, and the re-entrancy
    diagnostic. Fails when the resolution succeeds or when the raised
    message does not contain the expected fragment.
    """
    var failed = False
    var message = String("")
    try:
        _ = container.resolve[T]()
    except e:
        failed = True
        message = String(e)
    if not failed:
        raise Error(
            String("mjdi test: resolve[") + String("T") + String("] was expected to raise but succeeded")
        )
    if message.find(expected) == -1:
        raise Error(
            String("mjdi test: resolve raised the wrong error\n")
            + String("  expected to contain: ")
            + expected
            + String("\n  actual: ")
            + message
        )


def assert_trace_count[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: Int,
) raises:
    """Asserts the traced container recorded exactly `expected` events."""
    if container.trace_count() != expected:
        raise Error(
            String("mjdi test: expected ")
            + String(expected)
            + String(" trace events, got ")
            + String(container.trace_count())
            + String("\n")
            + container.trace_report()
        )


def assert_trace_last[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts the last recorded trace event contains `expected`.

    Typical assertions: `"construct: UserService"`, `"cache-hit: Repo"`,
    `"pre-destruct: Repo"` — the deterministic way to pin construction
    ordering and cache behavior in tests.
    """
    var count = container.trace_count()
    if count == 0:
        raise Error(
            String("mjdi test: expected last trace event to contain '") + expected + String("' but no events were recorded")
        )
    var last = container.trace_event(count - 1)
    if last.find(expected) == -1:
        raise Error(
            String("mjdi test: last trace event mismatch\n")
            + String("  expected to contain: ")
            + expected
            + String("\n  actual: ")
            + last
        )


def assert_stats_line[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut container: Container[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts the cache-statistics line contains `expected`.

    Typical assertions: `"hits=2"`, `"misses=1"`, `"constructions=3"`,
    `"releases=1"` — pin cache behavior without depending on the full
    counter list.
    """
    var report = container.stats_report()
    if report.find(expected) == -1:
        raise Error(
            String("mjdi test: stats report missing '")
            + expected
            + String("'\n  actual: ")
            + report
        )


def assert_trace_count_scope[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut scope: Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: Int,
) raises:
    """Asserts the traced scope recorded exactly `expected` events."""
    if scope.trace_count() != expected:
        raise Error(
            String("mjdi test: expected ")
            + String(expected)
            + String(" trace events, got ")
            + String(scope.trace_count())
            + String("\n")
            + scope.trace_report()
        )


def assert_stats_line_scope[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut scope: Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts a scope's cache-statistics line contains `expected`."""
    var report = scope.stats_report()
    if report.find(expected) == -1:
        raise Error(
            String("mjdi test: stats report missing '")
            + expected
            + String("'\n  actual: ")
            + report
        )


def assert_trace_last_scope[
    registry: ProviderChain & RuntimeChain & Defaultable & Movable & Deinitable,
    traced: Bool = False,
    collect_stats: Bool = False,
    reentrancy_guard: Bool = True,
    debug_tracking: Bool = False,
](
    mut scope: Scope[registry, traced, collect_stats, reentrancy_guard, debug_tracking],
    expected: String,
) raises:
    """Asserts a scope's last trace event contains `expected`."""
    var count = scope.trace_count()
    if count == 0:
        raise Error(
            String("mjdi test: expected last trace event to contain '") + expected + String("' but no events were recorded")
        )
    var last = scope.trace_event(count - 1)
    if last.find(expected) == -1:
        raise Error(
            String("mjdi test: last trace event mismatch\n")
            + String("  expected to contain: ")
            + expected
            + String("\n  actual: ")
            + last
        )
