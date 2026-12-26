---
name: error-address-is-codeptr-plus-y
description: "FIXED in runtime build 139, not released: nine places raised an error while Y was in use for something else, so the address after the @ named another line. A new .error_ needs the real Y first"
metadata:
  type: project
---

`RuntimeErrorHandler` takes the address of an error from `codePtr` plus Y, less one. Y is the
instruction pointer only until a handler uses it for something else. **Restore Y before `.error_`.**

`codePtr` moves only when Y passes 128 and at a jump, a `FOR` or a `GOSUB`, so a wrong Y gives an address
up to 128 bytes before the statement or 255 bytes after it. In a short program it often lands in the right
line by chance.

| statement | error | file | the fix |
|---|---|---|---|
| `DIM`, and an array created at its first use | `OUT OF MEMORY` | `commands/dim.asm` | `dimCodeY` holds Y |
| `LEFT$`, `MID$`, `RIGHT$` | `OUT OF MEMORY` | `functions/strings/substring.asm` | `ply`, `phy` before the allocation |
| a string stored in a variable or an element | `OUT OF MEMORY` | `strings/concrete.asm` | `_SCNoMemory` pulls Y |
| `GP.BSTR` | `OUT OF MEMORY` | `gpbstr.asm` | `StringInitialise` runs before the text bank is selected |
| `GP.FN` nested too deep | `OUT OF MEMORY` | `gpfncall.asm` | `ply`, `phy` for each slot |
| `READ` | `OUT OF DATA` | `commands/read.asm` | `_RBError` pulls Y |
| `^` | `OUT OF RANGE` | `scripts/genmapping.py` | `MapRangeError` pulls Y |
| `PRINT` of a string after `CMD` to a channel that is not open | `INPUT/OUTPUT ERROR` | `print/printvalues.asm` | the loop moves `zTemp0` and leaves Y alone |
| Ctrl+C at the start of a line | `BREAK PRESSED` | `x16_checkstop.asm` | `iny` |

- `GP.BSTR` inside a `GP.BANKED` region printed the bank of the text, `$06:`, for that of the region, `$05:`.
- Ctrl+C named the line before when the stop fell between two lines, 6 of 30 programs.
- `_SCNoMemory` and `_RBError` count on one return address above the Y that the caller saved.
  `StringConcrete` has one caller, `WriteStringZTemp0Sub`.
- `links.asm` is generated. The `ply` is in `genmapping.py`.

**Cost:** 15 bytes of core. A self-contained program keeps its size. `PRINT` of a long string takes 0.2%
longer. `LEFT$` takes the same time.

**The test** compiles each program at two places and compares the byte within the line. An address that is
right by chance does not move with its line. Programs that end with the kernal's stop flag set need an
emulator each. In R49 the flag is `$A80B` in bank 0, and `POKE`ing 255 there is Ctrl+C.

**Measured:** 86 programs that fail on a known line name that line in build 139, self-contained and
shared. Build 138 names it in 57. Build 139 also has the right line for 21 programs with `GP`
commands or `GP.BANKED` regions, and for 30 stops with Ctrl+C.

Related: [[banked-error-address-unplaceable]], [[second-dim-and-clr]],
[[gpc-core-page-cushion-below-gpbase]].
