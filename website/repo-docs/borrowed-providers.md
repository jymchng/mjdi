# Borrowed/reference providers: feasibility decision (P2-11)

**Status: deferred, with compiler evidence.** A *borrowed provider* — a
dependency handed out as a non-owning reference whose validity the
compiler proves — is not expressible through the provider machinery on
`mojo 1.2.0 (2016d0cd)`. This note records what the compiler proves, what
it cannot express, and the borrow-shaped access that DOES ship. No unsafe
emulation (raw pointers, unchecked lifetime assumptions, hidden ownership
tricks) is used anywhere.

## What the compiler proves (`experiments/exp12_borrowed_feasibility.mojo`)

1. **In-frame borrows work.** A method can return a borrow of its own
   field — `def value(ref self) -> ref[self.name] String` — valid exactly
   while the receiver is alive. This is the pattern `Inject[T].value()`
   uses: the consumer reads a reference into the wrapper's slot, for the
   wrapper's lifetime.
2. **A borrow cannot escape the receiver's lifetime in a struct.** A
   struct field cannot hold a `ref`-typed value: fields must own or copy
   their value. There is no lifetime parameterization for user structs on
   1.2.0, so a "borrowing view" type is not expressible.
3. **A borrow cannot cross the descriptor boundary.** A provider's
   `supply` constructs the instance *inside the callee* — the instance
   has no owner to borrow from at the return boundary. A non-owning
   provider hand-out is impossible by construction, independent of
   compiler quirks.
4. **The compiler-proven borrow shape that ships:** lend-once visitation.
   The linear-service overload (`container.resolve[T](visitor)`) lends
   the service to exactly one visitor and destroys it immediately after
   the call (and on the error path) — the borrow never escapes the call
   frame, which is what the borrow checker proves.

## The decision

A borrowed provider requires a value that survives the call frame while
aliasing a container/scope-owned instance (finding 2) or a provider that
returns a non-owning reference to a constructed instance (finding 3).
Neither is expressible; the ownership design (value semantics, copies for
cached lifetimes — `docs/known-limitations.md` §2) is the correct model
under these rules. **Deferred.**

## What ships instead (the safe borrow shapes)

- `Inject[T].value()` / `Assisted[P].value()` — in-frame borrows of the
  wrapper's slot.
- `All[T].value()` — a borrow of the resolved collection.
- The linear-service visitor overload — lend-once access with
  compiler-enforced exactly-once destruction (`docs/linear-services.md`).
- Copies for cached lifetimes: consumers own what they hold; sharing
  mutable state goes through a value provider holding an explicitly
  shared handle.

## Reopen criteria

The decision reopens when the compiler can express either a
borrow-holding struct field (lifetime-parameterized user types) or a
non-owning return across a generic descriptor boundary — re-run
`experiments/exp12_borrowed_feasibility.mojo` and record the outcomes
before designing any API.

## Related

- `docs/async-factories.md` — the sibling P2-06 feasibility decision.
- `docs/ownership-and-memory.md` — the ownership model.
