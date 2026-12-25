---
name: shared-test-warm-step-is-stale
description: "FIXED in shared_test.py: the WARM step runs the program twice, because a LOAD of GPC.RT alone does not make the runtime resident; the bootstrap also wants the magic at $A000 in bank 1"
metadata:
  type: project
---

The bootstrap (`source/application/source/compiler/bootstrap.asm`, `_BBCheck`) takes the warm path
only when the four magic bytes are at `RTBASE` and also at `$A000` in bank 1. They come from two
files, `GPC.RT.nnn.BIN` and `GP1.RT.nnn.BIN`. A driver that makes the runtime resident with
`LOAD"GPC.RT.nnn.BIN",8,1` alone goes cold. With the file scratched, that ends in `?RTC<nnn>`.

The WARM step of `source/unit-tests/shared-runtime/shared_test.py` runs the program once, scratches
both files, then loads and runs it again. It passes when the marker is printed twice and there is no
`?RT`. It puts both files back afterwards.

`LOAD"GP1.RT.nnn.BIN",8,1` after `BANK 1` is not a way to load the second file by hand. It leaves ROM
BASIC at `?OUT OF MEMORY ERROR`, and the next pasted lines fail.

**Measured on runtime build 136, 2026-12-25:** the whole test passes in 31 seconds. With the first
branch of `_BBCheck` patched to always go cold, the WARM step fails with `?RT`.

- After one run and with every runtime file scratched, four more runs of two programs work.
- A program with a GPB keyword reuses the handlers, and a core-only program runs after it.
- A program with a GPB keyword after a core-only one loads `GPB.RT.nnn.BIN` again, by design.

**How to apply:** a WARM failure is now a real fault in the bootstrap or the runtime.

Related: [[file-io-error-in-gpdo-key-loop]], [[headless-basl-build-recipe]],
[[paste-cannot-drive-a-running-program]].
