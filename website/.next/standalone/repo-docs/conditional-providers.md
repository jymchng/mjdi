# Conditional compilation providers (P2-09)

Provider sets that differ by **platform or feature flags** are selected
at compile time — with `comptime if`, not runtime branching. The selected
graph is the composed registry type, so it validates, exports, and
resolves exactly like any hand-written composition.

## Platform-conditional selection

```mojo snippet
comptime on_unix = CompilationTarget.is_linux() or CompilationTarget.is_macos()

comptime if on_unix:
    comptime selected_reg = (
        Registry()
        .register[PosixClock]()
        .register[Auditor]()
    )
else:
    comptime selected_reg = (
        Registry()
        .register[GenericClock]()
        .register[Auditor]()
    )

var app = Container[type_of(selected_reg)]()
```

Each branch builds **its own registry type**, so each branch compiles and
validates its own graph — conflicting implementations cannot hide in
unselected branches, and the selected graph is explicit in the type.
`CompilationTarget.is_linux()` / `.is_macos()` are the compiler's
compile-time platform queries (verified on the release platform; see the
compiler-compatibility matrix for the evidence tiers).

## Feature-conditional selection

The same pattern with an application feature flag (a `comptime` constant
or a build-time parameter):

```mojo snippet
comptime AUDITING = True

comptime feature_reg = (
    Registry()
    .register[Clock]()
    .register[Auditor]() if AUDITING else
    Registry().register[Clock]()
)
```

## Inspecting the selected graph

The selected composition is an ordinary registry value:

- `selected_reg.provides[PosixClock]()` — compile-time membership;
- `graph_json[type_of(selected_reg)]()` — the selected graph with every
  selected provider;
- `registry_summary[type_of(selected_reg)]()` — the summary line.

Tests can assert the selection: `tests/test_conditional.mojo` checks both
the platform branch and the feature branch, including that unconditional
registrations remain unaffected.

## Compiler limitations (documented, verified)

- Mojo's conditional composition selects **whole code paths**: an
  unselected branch still must compile as source, but it is never
  instantiated — its registry type is never validated and its services
  never constructed.
- `comptime if` conditions referencing enclosing generic structs can
  mis-evaluate on the target compiler (see
  `docs/known-limitations.md` §3); the conditional-selection pattern uses
  only top-level comptime constants and compiler queries, which evaluate
  reliably. The verified pattern is pinned by `tests/test_conditional.mojo`.
- Platform support claims follow the compiler-compatibility matrix
  (`docs/compiler-compatibility.md`): a platform-conditional branch is
  only *evidence-backed* for platforms the suite has run on.

## When to use it

Use conditional selection for platform variants (clock/FS implementations)
and build-time feature sets. Do not use it for runtime-conditional
behavior — resolve different implementations through different scopes or
keyed registrations instead; and do not branch on runtime values at
registration time (there is no such mechanism; registration is compile
time only).

## Tests

`tests/test_conditional.mojo` pins the platform-selection and
feature-selection patterns, selected-graph inspection, and unconditional
registration coexistence.
