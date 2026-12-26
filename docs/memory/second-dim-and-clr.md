---
name: second-dim-and-clr
description: "FIXED in runtime 137, not released: a second DIM raises ARRAY REDEFINED when it runs, several DIM lines compile, and CLR gives arrays their memory back; one rare case is open"
metadata:
  type: project
---

Which arrays exist is known only while the program runs. The compiler decided it from the order of the
source lines, which gave four faults in 1.2.3:

| program | X16 BASIC | GPC 1.2.3 |
|---|---|---|
| runs one `DIM` twice | `?REDIM'D ARRAY ERROR` | no error, the data is lost |
| `DIM A` on two lines, one of them runs | works | compile stops with `ARRAY REDEFINED` |
| `CLR`, then an array that has no `DIM` | works | `BAD ARRAY INDEX` |
| `CLR` and `DIM`, many times | works | `OUT OF MEMORY` |

**The error:** every array has a 2-byte slot, which holds 0 until the array is dimensioned. The compiler
writes the store to the slot straight after the `DIM` opcode. `CommandXDIM` reads the slot address out of
that store and raises `ARRAY REDEFINED` when the slot is not 0. The compiler has no such error.

**Arrays with no `DIM`:** the prologue at line `$FFFF` dimensions them to 0..10 and ends with `RETURN`.
`CommandClrCompile` writes `GOSUB $FFFF`, at the start of the program and after every `CLR`.

**Memory:** `ClearMemory` sets `availableMemory` from the operand of `.varspace`, the first opcode of
every program. `CommandVarSpace` only steps over its operand.

**Open:** an array has a `DIM` somewhere, and the program uses it while that `DIM` has not run since the
start or the last `CLR`. X16 BASIC makes it 0..10. GPC stops with `BAD ARRAY INDEX`. An example is
`IF BIG THEN DIM A(100)` and then `A(5)=1` with `BIG` 0. `ELSE DIM A(10)` avoids it. Creating the array
at its first use needs its type in the runtime, about 85 bytes by estimate. The embedded core has 79 left,
see [[gpc-core-page-cushion-below-gpbase]].

**Cost:** 40 bytes of runtime. The compiler is 75 bytes shorter. A program is 2 bytes shorter, plus 3
bytes for each `CLR`. The embedded runtime keeps its size.

**Measured against ROM BASIC, 2026-12-26:** 38 of 42 programs do the same, with the embedded runtime, the
shared runtime and `NOSTRIP`. Build 136 had 14. The other four are the open case. Seven programs with
`GP.BANKED` regions, `GP.IF` or `GP.ARRPTR` are right.

**At the next release:** change the texts on the second `DIM` in `README.md`, `RELEASE-NOTES.md`,
`GP-BASIC.md` section 8 and its help copies, the `DIM` warning at `SV.START`, both places on
`STR.FIELD$`, and the trap in `GPC-BASIC-TOOLS-SRC/edit/readme.md`.

See [[two-pass-compiler]] and [[runtime-storage-is-golden-ram]].
