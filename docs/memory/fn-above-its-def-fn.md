---
name: fn-above-its-def-fn
description: "FIXED in the compiler, not released: FN on a line above its DEF FN stopped the compile with BAD VALUE; a call into another bank still has to sit below"
metadata:
  type: project
---

`FNCompile` needs the address of the body, and the record of a function exists once its `DEF FN` is
read. A call above that line stopped the compile with `BAD VALUE`.

The first call of an unknown function creates the record itself, in `FNOpen`. The record holds an
alternative of `BlockAltTable` in place of the address, with bit 7 set at offset 5. `CommandDEF` places
the alternative with `BlockAltHere` and clears offset 5, so calls below it use the address. Pass two
reads the table, as `GP.IF` does. An entry that is still zero has no `DEF FN`, and the compile stops
with `BAD VALUE` at the line of the call.

**Dead code:** pass zero has no edge from the call to the `DEF FN`. `CommandDEF` sets `dcRetain` when a
call above has made the record, so the line stays.

**Banks:** pass one counts a call above as a three-byte `.fngosub`. A body in another bank needs
`.bgosub`, which is longer. Pass two then stops with `FN ABOVE ITS DEF FN IN ANOTHER BANK`. Inside one
region and inside low memory the order is free.

**Cost:** 214 bytes of compiler. The runtime and the compiled programs do not change. Each function
that is called above its `DEF FN` takes one more of the 2,048 alternatives.

**Measured against ROM BASIC, 2026-12-25:** 42 of 47 programs print the same, with the embedded and the
shared runtime. It was 1. The other five:

- No `DEF FN` at all: `BAD VALUE` when compiled, `?UNDEF'D FUNCTION ERROR` in ROM BASIC.
- `FN` runs before its `DEF FN` has run, 2 programs: GPC calculates the value, ROM BASIC stops.
- Two `DEF FN` of the same name, 2 programs: ROM BASIC takes the last one that ran. GPC compiles the
  second as a `SYNTAX ERROR` that stops the program when it gets there. This is open.

**To do at the next release:** in the known issues of README.md, replace the `DEF FN` line with the
limit on banks and the second `DEF FN`, and add the fix to RELEASE-NOTES.md.

See [[two-pass-compiler]], [[compiler-emitted-bank-switch]] and [[gp-defproc-one-line-calls]].
