# API Reference

Complete reference for mjdi 0.7.0 on Mojo 1.2.0. Signatures are quoted from
the source (`mjdi/*.mojo`); behavior summaries link to the deep-dive pages.
Everything listed under **Package exports** is importable from `mjdi`
directly; the **advanced surface** lives in `mjdi.provider` and is stable
enough to read but is primarily internal vocabulary.

## Package exports

```mojo
from mjdi import (
    Container,             # runtime container
    Scope,                 # scoped resolution context
    Registry,              # compile-time provider registry
    Injectable,            # construction contract
    InjectableLifecycle,   # lifecycle hooks (post_construct / pre_destruct)
    resolve_dependencies,  # default wiring machinery, public entry point
    Inject,                # dependency marker
    DependencyResolver,    # resolution capability trait
    validate_registry,     # explicit compile-time graph validation
    provider_kind,         # enum: class/value/factory/alias provider
    provider_scope,        # enum: transient/singleton/scoped
    LinearService,         # linear-service contract (destroy hook)
    LinearProvider,        # the linear provider descriptor
    is_linear,             # comptime query: carries the mjdi_linear annotation
    mjdi_linear,           # canonical annotation value (LinearMarker, label "mjdi:linear")
)
```

Advanced members importable from `mjdi.provider`:
`ProviderQueryable`, `ProviderSpec`, `ProviderContext`, `ProviderValidator`,
`ProviderChain`, `RuntimeChain`, `ChainLike`, `TypeChain`, `EmptyChain`,
`ClassProvider`, `ValueProvider`, `FactoryProvider`, `AliasProvider`, and
the `chain_*` dispatch helpers. These are the library's internal
vocabulary; they are exported for introspection and testing (example 10
uses `ProviderQueryable` bounds for its comptime report).

---

## Registry

*Source: `mjdi/registry.mojo`*

`struct Registry(ProviderChain, RuntimeChain, Defaultable, Movable, Deinitable)`

The empty provider registry — the starting point of every composition.
Registration methods return a **new** registry whose type encodes the
accumulated provider set; nothing is mutated. See
[Providers](providers.md) and
[Architecture → Registry](architecture.md#registry-an-immutable-type-level-linked-list).

```mojo
def register[T: Movable & Deinitable,
             scope: provider_scope = provider_scope.transient](
    self,
) -> ProviderRegistry[ClassProvider[T, scope], Self]
    where not conforms_to(T, LinearService)
```
Registers `T` as a class provider (constructed through its `Injectable`
contract). Duplicate registration of `T` is a compile-time error (guard
layer; authoritative check at container construction). The `where` clause
keeps this overload disjoint from the linear overload below: a struct
conforming to `LinearService` never matches here.

```mojo
def register[T: LinearService](
    self,
) -> ProviderRegistry[LinearProvider[T], Self]
```
The **linear overload of `register`** — there is no dedicated registration
method name. Overload resolution selects it automatically: a linear service
matches only this overload (the regular overload's `where` clause excludes
it), and an ordinary service matches only the regular one (the
`LinearService` trait bound excludes it). Compile-time asserts: the
`mjdi_linear` annotation is present (`mjdi/annotations.mojo`, verified by
`experiments/exp7`), and — on chained nodes — `T` is not already
registered. Linear services are constructed in place, lent to exactly one
visitor per use, and destroyed explicitly — see
[Linear services](linear-services.md).

```mojo
def register_value[T: Movable & Deinitable](
    self,
) -> ProviderRegistry[ValueProvider[T], Self]
```
Registers `T` as a value provider. Compile-time assert: `T` must conform to
`Copyable`. The runtime value is supplied later via
`Container.set_value[T]`.

```mojo
def register_factory[T: Movable & Deinitable,
                     factory: def() raises thin -> T,
                     scope: provider_scope = provider_scope.transient](
    self,
) -> ProviderRegistry[FactoryProvider[T, factory, scope], Self]
```
Registers the compile-time function `factory` as the construction logic for
`T`. Invoked at runtime; must not capture mutable state; may raise. With
the default `transient` scope the factory runs once per resolution;
`singleton` and `scoped` cache the product per owning context and hand out
copies (compile-time assert: `T` must conform to `Copyable` for cached
scopes). The factory is never invoked at registration or container
construction — only at the first resolution that needs the product.

```mojo
def use_value[T: Movable & Deinitable](
    self,
) -> ProviderRegistry[ValueProvider[T], Self]
```
Registers third-party `T` as a value provider — the `use_*` spelling for
types you do not own that cannot conform to `Injectable`. Identical
descriptor, validation, and diagnostics as `register_value` (`T: Copyable`;
value supplied per container via `set_value[T]`). See
[Third-party types](third-party.md).

```mojo
def use_provider[T: Movable & Deinitable,
                 factory: def() raises thin -> T,
                 scope: provider_scope = provider_scope.transient](
    self,
) -> ProviderRegistry[FactoryProvider[T, factory, scope], Self]
```
Registers third-party `T` with an explicit provider function — the
third-party spelling of `register_factory`, with the same scope parameter
and cached-scope `Copyable` requirement. See
[Third-party types](third-party.md).

```mojo
def register_alias[From: Movable & Deinitable, To: Movable & Deinitable](
    self,
) -> ProviderRegistry[AliasProvider[From, To], Self]
```
Binds `From` to the provider registered for `To`. Compile-time asserts:
`To` is registered, `To` is a class provider, `From` conforms to
`Injectable`, the alias chain is acyclic (depth budget 32). Aliasing an
already-registered `From` overrides it (last registration wins).

**Introspection** (inherited from `ProviderQueryable`, available on the
registry's *type* — `type_of(app_registry)`):

| Static method | Returns |
|---------------|---------|
| `provides[T]() -> Bool` | True when the chain provides `T` (movable-bound; not callable for linear types). |
| `provides_any[T]() -> Bool` | True when the chain provides `T` — the relaxed-bound query that also answers for linear services. |
| `kind_of[T]() -> provider_kind` | The provider kind registered for `T`. |
| `scope_of[T]() -> provider_scope` | The effective lifetime for `T` (aliases resolved to their targets). |

---

## Container

*Source: `mjdi/container.mojo`*

```mojo
struct Container[registry: ProviderChain & RuntimeChain
                            & Defaultable & Movable & Deinitable](
    ProviderContext, Defaultable
)
```

The runtime DI container specialized for `registry`. Constructing it
elaborates `validate_registry[registry]()`, then builds one registry-chain
instance that owns all runtime state (value slots, singleton/scoped
caches). The `type_of` spelling is required because the registry is a
compile-time value: `Container[type_of(app_registry)]()`.

```mojo
def __init__(out self)
```
Compile-time: runs the full graph validation (missing providers,
duplicates, lifetime conflicts, alias validity). Runtime: builds the empty
slot state. An invalid graph does not compile.

```mojo
def resolve[T: Movable & Deinitable](mut self) raises -> T
```
Resolves `T` according to its registered provider: constructs through the
`Injectable` contract (class), copies the supplied value (value), invokes
the factory (factory), or constructs `T` with the alias target's effective
scope (alias). Compile-time assert when `T` is unregistered. Scoped
providers raise at runtime — resolve them through a `Scope`. The
`Movable & Deinitable` trait bounds route `LinearService` conformers to
the visitor overload below — a linear service conforms to neither trait,
so it is never handed out by value.

```mojo
def resolve[T: LinearService](
    mut self,
    visitor: def(T) raises thin,
) raises
```
The linear overload of `resolve` — the linear-service consumption path.
The `T: LinearService` trait bound rejects non-linear types at overload
resolution; compile-time asserts: the `mjdi_linear` annotation is present
and a linear provider for `T` is registered. Runtime: constructs `T`
**in place** through the service's resolver-taking constructor
(`LinearService.__init__(out self, mut resolver)`), passes it to the thin
`visitor` as a borrowed reference exactly once, then consumes it with the
service's `destroy(deinit self)` method — on both the normal and the
error path (a visitor that raises does not leak the instance). No caching
at any level: every call is a complete construct-use-destroy cycle. See
[Linear services](linear-services.md).

```mojo
def set_value[T: Movable & Deinitable](mut self, var value: T) raises
```
Stores the runtime value for the value provider of `T`. Compile-time
asserts: `T` registered, and registered as a value provider. May be called
again to replace the value (transient consumers constructed later see the
new value; singletons do not — they snapshot at construction).

```mojo
def has_value[T: Movable & Deinitable](self) -> Bool
```
True when the runtime slot for `T` holds a value — supplied by `set_value`
for value providers, or by the canonical construction for cached
(singleton/scoped) providers. `False` before the first resolve of a cached
product and again after `close_scope()` releases it.

```mojo
def create_scope(self) raises -> Scope[Self.registry]
```
Opens a resolution scope. The container's filled value slots are **copied**
into the scope's slots at creation; later container `set_value` calls do
not affect existing scopes.

```mojo
def close(mut self) -> None
```
Releases every instance cached in this container: the canonical instances
of singleton providers, cached alias sources, and cached factory products
are dropped and re-constructed on the next resolution. Value slots survive
(configuration, not lifecycle state — the same rule as
`Scope.close_scope`). Cached instances whose type conforms to
`InjectableLifecycle` receive `pre_destruct` immediately before the
release; dropping the container without `close()` releases cached
instances through ordinary deinitialization with no lifecycle notification.
See [Lifecycle hooks](lifecycle.md).

---

## Scope

*Source: `mjdi/container.mojo`*

```mojo
struct Scope[registry: ProviderChain & RuntimeChain
                        & Defaultable & Movable & Deinitable](
    ProviderContext, Defaultable
)
```

A logical resolution context owning its own instance caches. Returned by
`create_scope()`. Implements the same `DependencyResolver` capability as
the container, so services resolved inside a scope have identical wiring.

```mojo
def resolve[T: Movable & Deinitable](mut self) raises -> T
```
Resolves in this scope's context: scoped providers cache one canonical
instance per scope; singletons and transients resolved through the scope
are cached/created **in the scope** (documented deviation — see
[Scopes and lifetimes](scopes-and-lifetimes.md#singleton)). Linear
services are consumed through the container's visitor overload.

```mojo
def set_value[T: Movable & Deinitable](mut self, var value: T) raises
```
Supplies the value for `T` **in this scope**, overriding the mirrored
container value for this scope only.

```mojo
def close_scope(mut self) -> None
```
Releases every instance cached in this scope. Cached instances whose type
conforms to `InjectableLifecycle` receive `pre_destruct` immediately
before the release (while still fully usable). Value slots survive
(configuration, not lifecycle state).

---

## Injectable

*Source: `mjdi/injectable.mojo`*

```mojo
trait Injectable(Defaultable, Movable, Deinitable):
    @staticmethod
    def create[R: DependencyResolver](mut r: R) raises -> Self
```

The construction contract. The **provided** implementation default-
constructs `Self`, populates every `Inject` field through the resolver,
and — when the struct also conforms to `InjectableLifecycle` — invokes
`post_construct` on the fully wired instance; conforming structs need only
a default constructor and `Inject[T]` fields.
Override `create` for derived state or hand-built construction — see
[Injectable](injectable.md#overriding-create). Invoked by the container on
every transient resolution, and once per container/scope for the canonical
construction of singleton/scoped providers.

```mojo
def resolve_dependencies[T: Injectable, R: DependencyResolver](
    mut r: R,
) raises -> T
```
Public entry point used by the default `create`; exported so custom
construction logic can reuse the default wiring machinery and then adjust
the result.

---

## InjectableLifecycle

*Source: `mjdi/lifecycle.mojo`*

```mojo
trait InjectableLifecycle:
    def post_construct(mut self) raises
    def pre_destruct(mut self)
```

The opt-in lifecycle contract for services mjdi constructs and caches.
Both methods are **required** (no default implementations — a conforming
struct missing either hook does not compile).

`post_construct` runs inside the default `Injectable.create` after every
`Inject` field is populated and before the instance is returned or cached:
on every transient resolution, and once per canonical construction of
singleton/scoped providers and alias sources. It may raise — the error
propagates out of `resolve` and nothing is cached.

`pre_destruct` runs immediately before mjdi releases a cached canonical
instance through `Scope.close_scope()` or `Container.close()` (class,
factory, and alias providers). It must not raise. Exclusions: transient
instances (caller-owned), consumer copies, value-provider slots
(configuration), and linear services (their own `destroy(deinit self)`
contract). Full invocation matrix and rules:
[Lifecycle hooks](lifecycle.md).

---

## Inject

*Source: `mjdi/inject.mojo`*

```mojo
struct Inject[T: Movable & Deinitable](ResolvableField, Defaultable)
```

The dependency marker. Declares a field as a dependency; the container
discovers marker fields by reflection and populates them during
construction. See [Dependency declaration](dependency-declaration.md).

```mojo
def __init__(out self)
```
Unresolved marker — what your default constructor assigns.

```mojo
def __init__(out self, var value: Self.T)
```
Resolved marker holding `value` — used by `create` overrides
(`instance.config = Inject[RetryConfig](r.resolve[RetryConfig]())`).

```mojo
def value(ref self) -> ref[self._slot._value] Self.T
```
Reference to the resolved dependency. **Aborts** when the marker was never
populated (service constructed outside mjdi). The returned view is
immutable — mutating methods cannot be called through it (see
[the immutable-reference rule](dependency-declaration.md#the-immutable-reference-rule)).

```mojo
def is_resolved(self) -> Bool
```
True once the container populated this marker.

```mojo
def cloned(self) -> Self where conforms_to(Self.T, Copyable)
```
Copy of the marker holding a copy of its dependency — the required spelling
inside copy constructors of `Copyable` services.

---

## DependencyResolver

*Source: declared in `mjdi/provider.mojo`; publicly re-exported from
`mjdi/dependency_resolver.mojo`*

```mojo
trait DependencyResolver:
    def resolve[T: Movable & Deinitable](mut self) raises -> T
```

The capability to resolve a requested type according to its registered
provider. Implementations: `Container[registry]` and `Scope[registry]`
(both additionally implement the internal `ProviderContext` surface the
descriptors use). User-facing appearance: the `R: DependencyResolver`
bound on `Injectable.create` and `resolve_dependencies`.

---

## provider_scope

*Source: `mjdi/provider.mojo`*

```mojo
__enum provider_scope:
    case transient
    case singleton
    case scoped
```

The lifetime of the instances a provider hands out. Used as a compile-time
parameter: `.register[T, provider_scope.singleton]()`. `transient` is the
default. Semantics: [Scopes and lifetimes](scopes-and-lifetimes.md).

**Comparison caveat:** Mojo 1.2.0 enums have no `__eq__`; compare
discriminants —

```mojo
comptime if scope._get_enum_discriminant() == provider_scope.singleton._get_enum_discriminant():
    ...
```

---

## provider_kind

*Source: `mjdi/provider.mojo`*

```mojo
__enum provider_kind:
    case class_provider
    case value_provider
    case factory_provider
    case alias_provider
```

The category a registered provider belongs to. Read via
`type_of(registry).kind_of[T]()` (same discriminant-comparison caveat).
Mostly consumed by tooling and introspection reports —
[Providers → Introspection](providers.md#introspection).

---

## validate_registry

*Source: `mjdi/dependency_graph.mojo`*

```mojo
def validate_registry[Q: AnyType]() -> None
```

Runs the whole compile-time validation walk (missing providers, cycles,
lifetime relationships, duplicate and alias checks) over the registry type
`Q`. Called automatically by `Container`/`Scope` constructors; exported so
applications and tests can trigger the same diagnostics explicitly — for
example, validating composed registries before the container site, as
`examples/layered_app/app.mojo` does.

---

## Bounds cheatsheet

| Symbol | Bounds / requirements | Enforced |
|--------|----------------------|----------|
| `register[T]` | `T: Movable & Deinitable` (+ `where not conforms_to(T, LinearService)`); `T: Injectable` | compile time |
| `register[T]` (linear overload) | `T: LinearService` (which extends `Defaultable`); `T` annotated `mjdi_linear`; not already registered | compile time |
| `register[T, singleton]` / `[T, scoped]` | additionally `T: Copyable` | compile time |
| `register_value[T]` | `T: Movable & Deinitable & Copyable` | compile time |
| `register_factory[T, f]` | `T: Movable & Deinitable`; `f: def() raises thin -> T`; + `T: Copyable` for cached scopes | compile time (cached scopes) |
| `use_value[T]` | `T: Movable & Deinitable & Copyable` | compile time |
| `use_provider[T, f]` | `T: Movable & Deinitable`; + `T: Copyable` for cached scopes | compile time (cached scopes) |
| `register_alias[F, To]` | both `Movable & Deinitable`; `To` registered **class** provider; `F: Injectable`; acyclic | compile time |
| `resolve[T](visitor)` (linear overload) | `T: LinearService` + annotated + registered; `visitor: def(T) raises thin` | compile time (asserts); runtime lifecycle |
| `Inject[T]` | `T: Movable & Deinitable` (linear types are excluded — a linear value cannot be stored in a marker) | trait bound |
| `Container[reg]` / `Scope[reg]` | `reg` = a registry chain type (use `type_of(...)`) | trait bound |
| `resolve[T]` | `T: Movable & Deinitable`; registered | compile time (unregistered) |
| `Injectable` conformers | `Defaultable` (inherited), `Movable`, `Deinitable`; + `Copyable` for cached lifetimes | compile time |
| `InjectableLifecycle` conformers | both hooks implemented with exact signatures (`post_construct(mut self) raises`, `pre_destruct(mut self)`); + `Injectable` for the construction hook | compile time (trait conformance) |

## Error behavior summary

| Condition | Phase | Raised as |
|-----------|-------|-----------|
| Invalid graph (any structural check) | compile time | `comptime assert` constraint failure |
| Unregistered resolve / non-value `set_value` | compile time | `comptime assert` constraint failure |
| Scoped resolved from container | runtime | `raise Error(...)` |
| Value provider without value | runtime | `raise Error(...)` |
| Factory raises | runtime | propagated `Error` |
| `post_construct` raises | runtime | propagated `Error` — nothing is cached; the next resolve re-constructs |
| `Inject.value()` unresolved | runtime | `abort` with diagnostic |

Full message text: [Diagnostics](diagnostics.md).
