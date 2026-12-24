---
name: program-without-end-crashes
description: "FIXED in 1.2.1 - a GPC program that ran off its last line without END printed its output and then crashed with CPU program counter reached $ffff; objects compiled with 1.2.0 or older still do"
metadata:
  type: project
---

**Fixed on 2026-12-24, for 1.2.1.** `SaveCodeAndExit` in `source/compiler/source/main/compiler.asm`
closed every program with `PCD_EXIT` ($D7). Its handler, `x16_exit.asm`, is `jmp $FFFF`, which stops
the emulator and is meant for test runs. The compiler now writes `END` there: `PCD_CMD_SHIFT`, then
the low byte of `PCD_END`. The user approved the four lines of asm.

Only `GPC.BIN` changes. The runtime stays build 133, and an object grows by one byte. An object
compiled with 1.2.0 or older keeps the crash until it is compiled again.

Tested on R49, embedded and shared: 13 programs with different last lines (`IF`, `NEXT`, `GOSUB`,
`REM`, `DATA`, an open file, an implicit array), four with `GP.BANKED` regions, and a compile started
from the front end. With 1.2.0, 13 of those 17 programs crash. With the fix all 17 return to
`READY.` and run a second time.

**How to apply:** a `$ffff` dump after correct output means an object from an old `GPC.BIN`. Check the
version the compiler prints, and [[tool-home-goes-stale]], before reading any code.

The 6-byte "empty PRG" of [[basload-label-and-variable-collide]] ended in the same dump. It is still
an empty program; it now returns to `READY.` with no output.

Related: [[headless-basl-build-recipe]], [[blitz-x16-basic-conformance]].
