# ===----------------------------------------------------------------------=== #
# Template: CLI application composition root.
# ===----------------------------------------------------------------------=== #
# The starting point for a command-line tool built on mjdi: configuration
# arrives as a runtime value (flags, environment, or argv — the wiring is
# the same), each command runs as an isolated scope, and the tool exits
# through one explicit shutdown.
#
# Run from the project root:
#
#     mojo run -I . templates/cli_app/app.mojo
#
# The application is self-testing: every assertion below must hold.

from std.testing import assert_true

from mjdi import (
    Container,
    Inject,
    Injectable,
    InjectableLifecycle,
    Registry,
    Scope,
    with_scope,
)
from mjdi.provider import provider_scope


# --- CLI configuration ---

struct CliOptions(Copyable):
    """Parsed command-line options (a value provider in real tools; argv
    parsing stays application code — mjdi is a DI library, not a CLI
    framework)."""

    var command: String
    var verbose: Bool

    def __init__(out self, var command: String, var verbose: Bool):
        self.command = command^
        self.verbose = verbose

    def __init__(out self, *, copy: Self):
        self.command = copy.command
        self.verbose = copy.verbose


# --- services ---

struct Reporter(Injectable, Copyable):
    """A shared output reporter honoring the verbosity flag."""

    var options: Inject[CliOptions]

    def __init__(out self):
        self.options = Inject[CliOptions]()

    def __init__(out self, *, copy: Self):
        self.options = copy.options.cloned()

    def line(self, text: String) -> String:
        if self.options.value().verbose:
            return String("verbose: ") + text
        return text


struct ListCommand(Injectable):
    """The `list` command: a transient service resolved per invocation."""

    var reporter: Inject[Reporter]

    def __init__(out self):
        self.reporter = Inject[Reporter]()

    def execute(self) -> String:
        return self.reporter.value().line(String("listing resources"))


struct ShowCommand(Injectable):
    """The `show` command."""

    var reporter: Inject[Reporter]

    def __init__(out self):
        self.reporter = Inject[Reporter]()

    def execute(self) -> String:
        return self.reporter.value().line(String("showing resource-42"))


struct ExitReport(Injectable, Copyable, InjectableLifecycle):
    """Lifecycle-aware exit state: finalized (flushed) at shutdown."""

    var executed: String

    def __init__(out self):
        self.executed = "none"

    def __init__(out self, *, copy: Self):
        self.executed = copy.executed

    def post_construct(mut self) raises:
        pass

    def pre_destruct(mut self):
        print("shutdown: exit report finalized")


# --- the composition root ---

comptime cli_registry = (
    Registry()
    .register_value[CliOptions]()
    .register[Reporter, provider_scope.singleton]()
    .register[ListCommand]()
    .register[ShowCommand]()
    .register[ExitReport, provider_scope.singleton]()
)


def run_command(mut scope: Scope[type_of(cli_registry)]) raises -> String:
    """One command invocation, isolated by the `with_scope` guard.

    Services are resolved by type; which command runs is a runtime
    decision made on the configuration value (argv parsing stays
    application code — mjdi is a DI library, not a CLI framework).
    """
    var options = scope.resolve[CliOptions]()
    if options.command == "list":
        return scope.resolve[ListCommand]().execute()
    return scope.resolve[ShowCommand]().execute()

def main() raises:
    # Startup: build the container (graph validation happens here), supply
    # the parsed options, and check runtime preconditions.
    var app = Container[type_of(cli_registry)]()
    app.set_value[CliOptions](CliOptions("show", True))
    var verdict = app.validate_runtime()
    if not verdict.valid:
        print(verdict.report)
        raise Error("startup validation failed")

    # One isolated command invocation (scope-guarded, closed exactly once).
    var output = with_scope(app, run_command)
    print(output)
    assert_true(output.find("verbose: showing resource-42") >= 0, "the verbose flag flows through the reporter")

    # A second invocation with a different command: the scope guard makes
    # per-command isolation a one-liner.
    app.set_value[CliOptions](CliOptions("list", False))
    var second = with_scope(app, run_command)
    print(second)

    # Shutdown: resolve the exit report (so its lifecycle hook has run),
    # then close the container — its pre_destruct finalizes the report.
    _ = app.resolve[ExitReport]()
    app.close()
    print("shutdown: cli container closed")

    print("PASS templates/cli_app")
