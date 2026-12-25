---
name: fn-above-its-def-fn
description: "FIXED in the compiler, not released: FN on a line above its DEF FN, and a second DEF FN of one name; both stop at a bank border"
metadata:
  type: project
---

`FNCompile` needs the address of the body. A call can sit above the `DEF FN`, and a program can hold
several `DEF FN` of one name. In ROM BASIC the last one that ran counts.

**The record:** the first call or the first `DEF FN` creates it, in `FNOpen`. A function takes five
entries in a row of `BlockAltTable`, the `FNC_` names in `functions.asm`. The record holds the number of
the first entry in place of an address. Offset 5 holds the number of `DEF FN` lines read, or `$80` while
there is none. The table lives on from pass one to pass two, and pass two reads the address there, as
`GP.IF` does. An address that is still zero has no `DEF FN`, and the compile stops with `BAD VALUE` at
the line of the call.

**A repeated `DEF FN`:** a hidden integer variable, the selector, holds the number of the one that ran
last, or 0 for the first. Each repeat compiles its body, a test of the selector that goes on to the one
before, and a store to the selector. The calls go to the last test. The first `DEF FN` compiles as it
does alone. The second moves its jump in pass one, through the table, so that it sets the selector to 0.
The layout is in the comment above `_CDAgain` in `deffn.asm`. A name can have 127.

**Dead code:** pass zero has no edge from a call to a `DEF FN` below it. `CommandDEF` raises `dcRetain`
when a call above has made the record, so the line stays.

**Banks:** pass one counts a call above as a three-byte `.fngosub`. A body in another bank needs
`.bgosub`, which is longer. Pass two then stops with `FN ABOVE ITS DEF FN IN ANOTHER BANK`. A repeat goes
on to the one before with a goto, which cannot select a bank. The compile stops with
`DEF FN AGAIN IN ANOTHER BANK` when they are not in the same region, or not both in low memory.

**Cost:** 639 bytes of compiler, 214 for the call above and 425 for the repeat. The runtime does not
change. A program that defines each name once compiles to the same bytes. The second `DEF FN` of a name
adds about 19 bytes to the program and each further one about 13, plus 2 bytes of variable. Every
function takes five of the 2,048 entries, and every `DEF FN` one more.

**Speed, 3,000 calls in jiffies, 2026-12-25:** ROM BASIC 74, one `DEF FN` 41, two 56 to 59, three with
the first in force 78.

**Measured against ROM BASIC, 2026-12-25:** 44 of 47 programs print the same with the embedded and the
shared runtime. The other three:

- No `DEF FN` at all: `BAD VALUE` when compiled, `?UNDEF'D FUNCTION ERROR` in ROM BASIC.
- `FN` runs before its `DEF FN` has run, 2 programs: GPC calculates the value, ROM BASIC stops.

Of 20 more programs with a repeated `DEF FN`, 19 print the same. The other one uses `FNA%(`, which GPC
takes and ROM BASIC refuses.

**To do at the next release:** in the known issues of README.md, replace the `DEF FN` line with the two
limits on banks, and add both fixes to RELEASE-NOTES.md.

See [[two-pass-compiler]], [[compiler-emitted-bank-switch]] and [[gp-defproc-one-line-calls]].
