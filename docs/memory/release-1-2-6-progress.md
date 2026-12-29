---
name: release-1-2-6-progress
description: "v1.2.6 release, runtime build 145: INPUT, READ, GET, SLEEP, CMD and VAL follow X16 BASIC; tag V1.2.6"
metadata:
  type: project
---

1.2.6 holds runtime builds 141 to 145: `CMD` in [[cmd-and-the-two-channels]], `GET#` and `GET` lists in
[[get-reads-with-getin]], and `SLEEP`, `READ`, `INPUT` and `VAL` in [[blitz-x16-basic-conformance]]. The open
bugs are under "Known issues" in `README.md` and OPEN in `TODO.md`.

`release/gpc-release-1.2.6.zip` was built on 2026-12-29: 359 files, 1,608,957 bytes, SHA-256
`a6b3ef137a81e63bb019317fc169ab8b917e3dcdf4e3129145e26a5a21dc4da1`. Against 1.2.5 only the compiler, the
runtimes, the programs compiled with them, README.md and RELEASE-NOTES.md differ,
and the build numbers in GPBMODS and GUI-LITE. The manual and its help copies are those of 1.2.5.

Each fix had the tests that cover it. The full set of test jobs last ran on build 143. The programs of the zip
were started once each.

The steps and traps of [[release-1-2-1-progress]], [[release-1-2-2-progress]] and [[release-1-2-4-progress]]
hold.
