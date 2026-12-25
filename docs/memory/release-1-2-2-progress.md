---
name: release-1-2-2-progress
description: "v1.2.2 release, runtime build 135: three fixes over 1.2.1; published on GitHub 2026-12-25"
metadata:
  type: project
---

1.2.2 fixes three bugs of 1.2.1: [[for-loop-with-a-float-start]], [[float-compare-slack]] and
[[one-line-loop-temporaries]].

`release/gpc-release-1.2.2.zip` was built on 2026-12-25: 359 files, 1,605,669 bytes, SHA-256
`7190568a405667bf2f2d0d865950205598693273e5684f66fcd2ccc0d573f4a3`. Against 1.2.1 only the compiler,
the runtimes, the programs compiled with them, README.md and RELEASE-NOTES.md differ, and the build
numbers in GPBMODS and GUI-LITE.

Published on 2026-12-25 as `V1.2.2`, tag on `187f36b`, marked Latest:
https://github.com/jakebullet70/x16-blitz-compiler/releases/tag/V1.2.2. The download has the SHA-256
above.

The steps and traps of [[release-1-2-1-progress]] hold. KVBIN-PROG8 is left out of the sample build,
because it needs Java and does not depend on GPC.
