---
name: gpasm-label-cannot-start-with-a
description: "FIXED 2026-12-27: a GP.ASM operand that names a label starting with A was a syntax error up to 1.2.4; a bare A is still the accumulator"
metadata:
  type: project
---

**FIXED 2026-12-27, in the compiler only.** Up to 1.2.4 `BNE ACLP`, `JSR ADDUP` and `LDA ARRAY` all stop the
compile with `SYNTAX ERROR @ <line>`, naming the line that uses the label. Found 2026-09-16 while writing the
`ACPTR` probe.

`AsmParseOperand` in `source/compiler/source/commands/gpasmcode.asm` tests for accumulator mode before it
tries a name. It took any operand starting with `A` as the accumulator. It now looks at the character after
the `A` with `ConvertHexStyle`: a digit or a letter makes the operand a label.

- **A bare `A` is still the accumulator**, also when the block has a label named `A`. `JMP A` and `LDA A` are
  syntax errors.
- `ASL A,X`, `ASL A B` and `ASL A+1` are syntax errors on their own line, as before.
- A label that is used and never defined is reported on the `GP.ENDASM` line, whatever its first letter.
- The runtime is not changed, so its build number stays 140. `GPC.BIN` is 9 bytes longer.

**The check:** compile a block with labels starting with `A`, and again with `Q` in place of the `A`. The two
objects have the same bytes, because labels are not in the object.

`README.md`, `RELEASE-NOTES.md` and `GPC-BASIC/GP-BASIC.md` list the bug as a known issue. The entries go at
the next release.

Related: [[gpasm-implementation-status]], [[gpasm-fixups-retired-by-two-passes]],
[[overlay-in-prg-research]].
