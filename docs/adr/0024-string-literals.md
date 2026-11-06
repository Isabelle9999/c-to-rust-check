# 0024 String literals

Status: accepted, 2026-11-06

## Context

C11 6.4.5 makes a string literal an array of `char` with static storage
duration, holding its bytes and a null; a program that writes to one has
undefined behavior (6.4.5p7, J.2 entry 33). 6.7.9p14 lets an array of a
character type be initialized by one. The front end rejected every
literal.

## Decision

- JSON schema 11: `{"kind": "strlit", "bytes": [b]}`, the bytes without
  the null; a static's `"literal": [b]` marks a literal's object. The front
  end reads each joined piece from the source, since pycparser joins them
  as text, and rejects trigraphs where they change the program, since gcc
  replaces them and pycparser does not.
- The importer turns each literal into a static `char[n + 1]` named apart
  from every other name, `CStatic.lit` holding its bytes, and the literal
  into a reference to it. Identical literals share one object.
- The memory model gains `Block.literal`: `initStatics` marks a literal's
  block read-only as a literal, and `store` and `storeBytes` fail with
  `MemError.literal` there, which a run reports as the trap `literalWrite`.
- `resolveInit` initializes a character array from a literal byte by byte,
  with the null if there is room (p14), and rejects a literal longer than
  its array (p2) or for an array of another type.
- The renderer writes a literal's object back as the literal.

## Grounds

As an object, a literal needs nothing new from the semantics but a
read-only flag: indexing, decay, `sizeof`, address constants and the
static setup all apply as to any static array. A separate trap keeps J.2's
two entries apart: a write to a literal (33) is not a write through a
pointer to a `const` object (64). Reading each piece from the source is the
only way to know where one escape ends, since pycparser's joined text has
lost it.

## Consequences

The semantics version goes to 8. Programs with string literals run, and a
write to one traps at its location. Wide and UTF literals stay rejected.
Compound literals come next.

## Alternatives considered

A core expression for a literal, its bytes in it: every pass would need a
case for it, and the memory for its object would still have to come from
somewhere. A separate trap only in detection mode: a write to a literal is
undefined in both modes, as a write to a `const` object is.
