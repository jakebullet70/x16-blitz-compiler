---
name: release-1-2-1-progress
description: "v1.2.1 release, runtime build 134: seven fixes over 1.2.0; what staging it needed on a fresh clone"
metadata:
  type: project
---

1.2.1 fixes the crash without `END` ([[program-without-end-crashes]]) and six bugs of the review:
`FOR ... STEP n`, `-X^2`, the rest of a line after `DEF FN` and after `DATA`, signs in `VAL`, `READ`
and `INPUT`, and `INPUT#` past the end of a file. The user approved the asm for these. The known
problems that stay are in README.md.

`release/gpc-release-1.2.1.zip` was built on 2026-12-25: 359 files, 1,605,307 bytes. Against 1.2.0
only the compiler, the runtimes, the programs compiled with them, README.md and RELEASE-NOTES.md
differ, and the build numbers in GPBMODS and GUI-LITE.

Published on GitHub on 2026-12-25, tag `V1.2.1` on `0c8ef2c`. The repo is a fork, so `gh release`
without `-R jakebullet70/x16-blitz-compiler` works on the parent repo.

**How to apply:** a fresh clone needs these before `release.sh stage`:

- `make install`, or the samples find no tool home.
- `BASLOAD-GPC/build/` is not in git, and cc65 is not installed on this PC. Without the folder the
  stage ships a placeholder for BASLOAD-GPC.PRG and leaves out three files. The three files come from
  the last release zip, as long as `BASLOAD-GPC/src` matches its `BASLOAD-SRC.ZIP`.
- `core.autocrlf` gives the sources CRLF line ends, where the 1.2.0 zip has LF in most files. The
  staged files got the line ends of 1.2.0 before the zip step.
- KVBIN-PROG8 needs Java, and a failed build deletes its PRG. It does not depend on GPC, so the
  tracked PRG stays right.

See [[release-1-2-0-progress]] and [[release-samples-shape]].
