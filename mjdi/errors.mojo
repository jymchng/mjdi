# ===----------------------------------------------------------------------=== #
# mjdi: a compile-time-first dependency injection library for Mojo.
# ===----------------------------------------------------------------------=== #
# Diagnostic message builders for mjdi.
#
# All messages that surface in `comptime assert` diagnostics are assembled at
# compile time from reflected type names, so a failed validation points at the
# exact consumer/dependency pair instead of leaking generic machinery.
#
# The helpers in this module are internal to mjdi.
#

from std.reflection import reflect


@inline(.always)
def type_name[T: AnyType]() -> String:
    """Returns the readable name of `T` as a compile-time string.

    Reflection reports module-qualified names (for example
    `examples.app.UserService`); mjdi strips everything before the final
    dot so diagnostics read like user source code, while keeping any
    parameter list intact.
    """
    comptime qualified = reflect[T].name()
    comptime bracket = qualified.find("[")
    comptime if bracket == -1:
        comptime parts = qualified.split(".")
        comptime last = parts[len(parts) - 1]
        return String(comptime (last))
    else:
        comptime head = qualified[byte=:bracket]
        comptime parts = head.split(".")
        comptime last = parts[len(parts) - 1]
        comptime parameters = qualified[byte=bracket:]
        return String(comptime (last + parameters))


@inline(.always)
def duplicate_provider_message[T: AnyType]() -> String:
    """Message for registering the same service type twice.

    Stable diagnostic ID: MJDI-E004 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: duplicate provider registration for '"
        + type_name[T]()
        + "'. Each service type may only be registered once per registry."
        + " [diagnostic MJDI-E004]"
    )
    return msg








@inline(.always)
def scoped_from_container_message[T: AnyType]() -> String:
    """Message for resolving a scoped provider without a scope.

    Stable diagnostic ID: MJDI-R001 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: '"
        + type_name[T]()
        + "' is registered with the scoped lifetime and can only be resolved "
        + "through a Scope (obtain one with container.create_scope() or the "
        + "with_scope guard), not directly from the container."
        + " [diagnostic MJDI-R001]"
    )
    return msg


@inline(.always)
def value_not_provided_message[T: AnyType]() -> String:
    """Message for resolving a value provider whose value was never set.

    Stable diagnostic ID: MJDI-R002 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: '"
        + type_name[T]()
        + "' is registered as a value provider but no value has been "
        + "provided. Call container.set_value["
        + type_name[T]()
        + "](value) before resolving it — or run container.validate_runtime()"
        + " at startup to catch every missing value up front."
        + " [diagnostic MJDI-R002]"
    )
    return msg


@inline(.always)
def not_copyable_message[T: AnyType, kind: StaticString]() -> String:
    """Message for providers that hand out copies of a non-copyable type.

    Stable diagnostic ID: MJDI-E002 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: "
        + kind
        + " provider '"
        + type_name[T]()
        + "' requires the provided type to conform to Copyable because "
        + "consumers receive copies of the canonical instance (Mojo value "
        + "semantics). Make the type Copyable or use a transient provider."
        + " [diagnostic MJDI-E002]"
    )
    return msg


@inline(.always)
def alias_target_missing_message[T: AnyType, target: AnyType]() -> String:
    """Message for an alias whose target type is not registered.

    Stable diagnostic ID: MJDI-E001 (see diagnostics/catalog.json). The
    validation-time variant in provider.mojo reports the same condition
    with the same ID.
    """
    comptime msg = (
        "mjdi: alias for '"
        + type_name[T]()
        + "' targets '"
        + type_name[target]()
        + "', which is not registered in this registry."
        + " [diagnostic MJDI-E001]"
    )
    return msg


@inline(.always)
def not_injectable_message[T: AnyType]() -> String:
    """Message for a class provider whose type is not Injectable.

    Stable diagnostic ID: MJDI-E003 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: class provider '"
        + type_name[T]()
        + "' does not conform to the Injectable trait. Conform the struct to "
        + "Injectable (or register it as a value or factory provider instead)."
        + " [diagnostic MJDI-E003]"
    )
    return msg




@inline(.always)
def unresolved_dependency_message[T: AnyType]() -> String:
    """Runtime message when Inject.value() is read before resolution.

    Stable diagnostic ID: MJDI-A001 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: dependency of type '"
        + type_name[T]()
        + "' was never resolved. Inject fields are populated by the "
        + "container; construct instances through Container.resolve (or "
        + "Injectable.create) instead of calling the struct constructor "
        + "directly. [diagnostic MJDI-A001]"
    )
    return msg


# ===----------------------------------------------------------------------=== #
# Runtime factory-failure diagnostic (P0-08)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def factory_failure_message[T: AnyType](cause: String, operation: StaticString) -> String:
    """Message for a registered factory function that raised at runtime.

    The factory's own error text is preserved verbatim in the cause
    section (Mojo errors are plain messages, so mjdi keeps the original
    cause readable instead of replacing it). Stable diagnostic ID:
    MJDI-R004 (see diagnostics/catalog.json).
    """
    comptime head = (
        "mjdi: the factory function for '"
        + type_name[T]()
        + "' raised while "
    )
    return (
        head
        + String(operation)
        + String(". Underlying cause: ")
        + cause
        + String(
            "\n  Factories may raise; handle the error at the resolve site "
            "or fix the factory's unhandled condition. [diagnostic MJDI-R004]"
        )
    )


# ===----------------------------------------------------------------------=== #
# Linear-service diagnostics
# ===----------------------------------------------------------------------=== #


# ===----------------------------------------------------------------------=== #
# Override and re-entrancy diagnostics
# ===----------------------------------------------------------------------=== #


@inline(.always)
def override_missing_target_message[T: AnyType]() -> String:
    """Message for an override registration whose target is unregistered.

    Reported at registration time (when method bodies execute) and during
    graph validation (which `Container` construction always monomorphizes,
    so the check is reliable for `comptime` registry chains too).
    """
    comptime msg = (
        "mjdi: cannot override the provider for '"
        + type_name[T]()
        + "': no provider for it is registered in this registry. Override "
        + "replaces an existing registration — register the service first "
        + "(Registry().register["
        + type_name[T]()
        + "]() or a value/factory provider), then override it."
        + " [diagnostic MJDI-E008]"
    )
    return msg


@inline(.always)
def reentrancy_detected_message[T: AnyType](path: String) -> String:
    """Message for a re-entrant (recursive) resolution detected at runtime.

    Built at runtime: the resolution path is live data. See
    `docs/reentrancy.md` for the guard, and the diagnostic catalog entry
    MJDI-R003 for the full quick-fix text.
    """
    comptime head = (
        "mjdi: re-entrant resolution of '"
        + type_name[T]()
        + "' detected while it is already being resolved. "
    )
    comptime mid = "Resolution path: "
    comptime tail = (
        ". This is a dependency cycle the compile-time graph validation "
        "cannot see: it is created by custom construction code (a custom "
        "create override or a linear constructor) resolving services that "
        "resolve this service again. [diagnostic MJDI-R003] Break the "
        "cycle by restructuring the custom construction path, or remove "
        "the re-entrant resolve call."
    )
    return head + mid + path + tail


# ===----------------------------------------------------------------------=== #
# Linear-service diagnostics
# ===----------------------------------------------------------------------=== #


@inline(.always)
def linear_missing_annotation_message[T: AnyType]() -> String:
    """Message for registering a LinearService-conforming type that does not
    carry the `mjdi_linear` annotation."""
    comptime msg = (
        "mjdi: '"
        + type_name[T]()
        + "' conforms to the LinearService trait but does not carry the "
        + "'mjdi:linear' annotation. Add @__annotation(mjdi_linear) above "
        + "the struct (mjdi_linear is exported by mjdi) so the registry "
        + "recognizes it as a linear service, then register it with "
        + "Registry().register[T]() — the overload selected for "
        + "LinearService conformers. [diagnostic MJDI-E006]"
    )
    return msg


@inline(.always)
def linear_no_provider_message[T: AnyType]() -> String:
    """Message for consuming an unregistered linear service with the visitor
    overload of resolve[T]."""
    comptime msg = (
        "mjdi: no provider is registered for the linear service '"
        + type_name[T]()
        + "'. Register it with Registry().register[T]() before "
        + "consuming it with container.resolve[T](visitor)."
        + " [diagnostic MJDI-E009]"
    )
    return msg


@inline(.always)
def resolve_requires_annotation_message[T: AnyType]() -> String:
    """Message for calling the visitor overload of resolve[T] with a
    LinearService-conforming type that is not annotated as linear."""
    comptime msg = (
        "mjdi: container.resolve[T](visitor) requires '"
        + type_name[T]()
        + "' to carry the 'mjdi:linear' annotation. Add "
        + "@__annotation(mjdi_linear) above the struct (mjdi_linear is "
        + "exported by mjdi). [diagnostic MJDI-E010]"
    )
    return msg


@inline(.always)
def linear_supply_unreachable_message[T: AnyType]() -> String:
    """Message for the unreachable value-returning supply path of a linear
    provider."""
    comptime msg = (
        "mjdi: internal: linear service '"
        + type_name[T]()
        + "' cannot be supplied through the value-returning provider path. "
        + "Linear services are consumed with container.resolve[T](visitor), "
        + "which constructs the instance in place, lends it to the visitor "
        + "exactly once, and destroys it explicitly. [diagnostic MJDI-E005]"
    )
    return msg

# ===----------------------------------------------------------------------=== #
# P2 runtime diagnostics (optional, multi-binding, assisted)
# ===----------------------------------------------------------------------=== #


@inline(.always)
def optional_unsupported_message[T: AnyType]() -> String:
    """Message for resolve_optional on a resolver that does not
    implement the optional-dependency contract.

    Stable diagnostic ID: MJDI-R005 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: this resolver does not implement optional dependency "
        "resolution for '"
        + type_name[T]()
        + "'. Container and Scope answer it from their compile-time "
        "registries; a custom DependencyResolver must implement "
        "resolve_optional explicitly. [diagnostic MJDI-R005]"
    )
    return msg


@inline(.always)
def multi_unsupported_message[T: AnyType]() -> String:
    """Message for resolve_all on a resolver that does not implement the
    multi-binding contract.

    Stable diagnostic ID: MJDI-R006 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: this resolver does not implement multi-binding resolution "
        "for '"
        + type_name[T]()
        + "'. Container and Scope walk their compile-time registry "
        "chains; a custom DependencyResolver must implement resolve_all "
        "explicitly. [diagnostic MJDI-R006]"
    )
    return msg


@inline(.always)
def multi_reentrancy_message[T: AnyType](path: String) -> String:
    """Message for a cycle that re-enters a multi-binding collection of
    `T` while it is being resolved.

    Stable diagnostic ID: MJDI-R007 (see diagnostics/catalog.json).
    """
    comptime head = (
        "mjdi: multi-binding resolution cycle detected for '"
        + type_name[T]()
        + "': an element's construction re-entered the collection's own "
        "resolution. Resolution path: "
    )
    comptime tail = (
        ". Break the cycle by restructuring the element graph, or resolve "
        "the collection after the element's construction completes. "
        "[diagnostic MJDI-R007]"
    )
    return head + path + tail


@inline(.always)
def factory_dep_unregistered_message[T: AnyType, D: AnyType]() -> String:
    """Message for a factory whose declared dependency is not registered.

    Stable diagnostic ID: MJDI-E027 (see diagnostics/catalog.json).
    """
    comptime msg = (
        "mjdi: the factory for '"
        + type_name[T]()
        + "' declares a runtime dependency on '"
        + type_name[D]()
        + "', which is not registered in this registry. Declared factory "
        "dependencies join compile-time validation (P2-12); register the "
        "dependency or drop the declaration. [diagnostic MJDI-E027]"
    )
    return msg


@inline(.always)
def assisted_context_unsupported_message[T: AnyType]() -> String:
    """Message for resolve_assisted on a resolver that does not implement
    the assisted-injection contract.

    Stable diagnostic ID: MJDI-R008 (see diagnostics/catalog.json); the
    runtime stage matches the optional (R005) and multi-binding (R006)
    resolver defaults, which raise for the same reason.
    """
    comptime msg = (
        "mjdi: this resolver does not implement assisted construction "
        "for '"
        + type_name[T]()
        + "'. Container and Scope construct assisted services with "
        "assisted[T](param); a custom DependencyResolver must implement "
        "resolve_assisted explicitly. [diagnostic MJDI-R008]"
    )
    return msg

