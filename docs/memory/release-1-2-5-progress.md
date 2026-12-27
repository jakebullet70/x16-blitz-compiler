---
name: release-1-2-5-progress
description: "v1.2.5 release, runtime build 140: one GP.ASM fix over 1.2.4; only GPC.BIN and the texts changed; tag V1.2.5"
metadata:
  type: project
---

1.2.5 fixes one bug of 1.2.4: a `GP.ASM` operand can name a label that starts with `A`
([[gpasm-label-cannot-start-with-a]]).

`release/gpc-release-1.2.5.zip` was built on 2026-12-27: 359 files, 1,607,519 bytes, SHA-256
`5a796f65a5ae59b0497a1f678f6d729a6244afccc58c6ed1ec9488dc27a15af4`. Against 1.2.4 only `GPC.BIN`,
README.md, RELEASE-NOTES.md, the manual and its help copies differ.

The runtime is build 140, as in 1.2.4, and the samples were not compiled again. The new `GPC.BIN` gives the
same objects as the old one for all 14 tokenised programs in the tree.

`make variables` in `source/unit-tests/compiler-runtime` can fail with `BAD VALUE`. It makes up its variable
names, and `TI$` is one of them. `TI$` takes only a time. Run it again.

The steps and traps of [[release-1-2-1-progress]], [[release-1-2-2-progress]] and [[release-1-2-4-progress]]
hold.
