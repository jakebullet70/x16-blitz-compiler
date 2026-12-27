---
name: release-1-2-4-progress
description: "v1.2.4 release, runtime build 140: seven fixes over 1.2.3; zip built 2026-12-27, tag V1.2.4"
metadata:
  type: project
---

1.2.4 fixes seven bugs of 1.2.3: `DIM` and arrays before their `DIM` in [[second-dim-and-clr]], error
addresses in [[error-address-is-codeptr-plus-y]], reads from a file that is not open in
[[read-from-a-closed-file-waits-for-the-keyboard]], and `PRINT#5` and `CMD 5` with nothing after them, both
in `TODO.md`. The user released it with other bugs still open. They are under "Known issues" in `README.md`
and OPEN in `TODO.md`.

`release/gpc-release-1.2.4.zip` was built on 2026-12-27: 359 files, 1,608,286 bytes, SHA-256
`fd784e13711f045ac7b8cb4a412d45efb9341ea7fe4214276f070d0c9bfbad19`. Against 1.2.3 only the compiler, the
runtimes, the programs compiled with them, README.md, RELEASE-NOTES.md, the manual and its help copies
differ, and the build numbers in GPBMODS and GUI-LITE.

The help index holds 6,302 characters and is at 6,292. A longer heading in `GP-BASIC.md` makes `MKHELP.PY`
stop with `INDEX DOES NOT FIT` and write nothing.

A test or build that tokenises can crash about once in 256 starts. The driver in `build_basl.py` and in three
`BASLOAD-GPC` scripts takes 42 at address 1024 for "the tokeniser is loaded", and x16emu starts with random
memory. Run it again. `BASLOAD-GPC.PRG` also checks the first byte of the engine and is not affected.

The steps and traps of [[release-1-2-1-progress]] and [[release-1-2-2-progress]] hold.
