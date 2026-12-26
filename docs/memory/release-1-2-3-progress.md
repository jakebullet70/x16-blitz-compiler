---
name: release-1-2-3-progress
description: "v1.2.3 release, runtime build 136: four fixes over 1.2.2; zip built 2026-12-25, tag V1.2.3"
metadata:
  type: project
---

1.2.3 fixes four bugs of 1.2.2: [[negative-fractions-round-down]], [[for-index-changed-in-the-body]],
and `FN` above its `DEF FN` and a second `DEF FN` of one name, both in [[fn-above-its-def-fn]].

`release/gpc-release-1.2.3.zip` was built on 2026-12-25: 359 files, 1,606,453 bytes, SHA-256
`d08ca7cdd77c840584d3a5eba7f1f6d6788f9757592330a77a4767f04f7fad0a`. Against 1.2.2 only the compiler,
the runtimes, the programs compiled with them, README.md and RELEASE-NOTES.md differ, and the build
numbers in GPBMODS and GUI-LITE.

The steps and traps of [[release-1-2-1-progress]] and [[release-1-2-2-progress]] hold.
