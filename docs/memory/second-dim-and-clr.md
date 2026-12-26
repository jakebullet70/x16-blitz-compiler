---
name: second-dim-and-clr
description: "FIXED in runtimes 137 and 138, not released: a second DIM raises ARRAY REDEFINED when it runs, CLR gives arrays their memory back, and an array used before its DIM is created 0..10 at its first use"
metadata:
  type: project
---

Which arrays exist is known only while the program runs. The compiler decided it from the order of the
source lines, which gave six faults in 1.2.3:

| program | X16 BASIC | GPC 1.2.3 |
|---|---|---|
| runs one `DIM` twice | `?REDIM'D ARRAY ERROR` | no error, the data is lost |
| `DIM A` on two lines, one of them runs | works | compile stops with `ARRAY REDEFINED` |
| `CLR`, then an array that has no `DIM` | works | `BAD ARRAY INDEX` |
| `CLR` and `DIM`, many times | works | `OUT OF MEMORY` |
| uses an array whose `DIM` has not run | 0..10 | `BAD ARRAY INDEX`, or it overwrites other variables with no error |
| more than 32 arrays with no `DIM` | works | the compile stops |

**The slot:** every array has a 2-byte variable that holds the offset of its data, or 0 until the array is
dimensioned. Offset 0 is the first variable of the program, so an index through an empty slot reads and
writes variables.

**The code:** `DIM`, `ARRAY1` and `ARRAY` are followed by `<slot>`, the opcode that reads the array's
variable. It is not executed. The type bits in it are the element type. `WriteArraySlot` in the compiler
writes it, and `ArraySlot` in the runtime reads it.

**The error:** `CommandXDIM` raises `ARRAY REDEFINED` when the slot is not 0. The compiler has no such
error.

**First use:** `ArrayConvert` and `ArrayConvert1` find 0 in the slot, dimension the array to 0..10 for each
index (`_ACCreate`) and start again. `GP.ARRPTR(A())` compiles to `0 ARRAY1 <slot>` and the keyword, so it
creates the array too. The compiler keeps no list of arrays. Line `$FFFF` is only the end of the line
table.

**Limits:**
- `{A()}` in a `GP.ASM` block is the address of the slot. It creates nothing. `DIM` the array or use it in
  BASIC before the block reads the slot. Read from the code, not tested.
- The created array takes one place on the evaluation stack for each index, above the stack in use. The
  stack has 12 places and no check.

**Memory:** `ClearMemory` sets `availableMemory` from the operand of `.varspace`, the first opcode of
every program. `CommandVarSpace` only steps over its operand.

**Cost of build 138:** 28 bytes of runtime, see [[gpc-core-page-cushion-below-gpbase]]. The compiler is 275
bytes shorter. The 14 sample programs are 4 to 24 bytes shorter. A loop on one array element takes 6 to 7%
fewer jiffies.

The low memory reserved for a program with `GP.BANKED` regions can move by a page either way when its code
changes by a few bytes. `GPBankRelocate` pads each region to a page and counts the padding in the tail of
the next one. Build 138 gives `EDIT` 256 bytes more and `GPBMODS`, `GPC.ERR` and `GUI-FIELD-EDIT` 256
bytes less than build 137. The other ten samples keep theirs.

**Measured against ROM BASIC, 2026-12-26:** 42 of 42 `DIM` and `CLR` programs do the same, and 22 of 23 programs for
the first use, with the embedded runtime, the shared runtime and `NOSTRIP`. Of the 42, build 137 had 38 and
build 136 had 14. The one left is `A(-1)`: `BAD ARRAY INDEX` for `?ILLEGAL QUANTITY ERROR`. Thirteen programs
with `GP.BANKED` regions, `GP.IF` or `GP.ARRPTR` are right.

**At the next release:** change the texts on the second `DIM` in `README.md`, `RELEASE-NOTES.md`,
`GP-BASIC.md` section 8 and its help copies, the `DIM` warning at `SV.START`, both places on
`STR.FIELD$`, and the trap in `GPC-BASIC-TOOLS-SRC/edit/readme.md`. Add the `{A()}` limit to the `{VAR}`
table in `GP-BASIC.md`.

See [[two-pass-compiler]] and [[runtime-storage-is-golden-ram]].
