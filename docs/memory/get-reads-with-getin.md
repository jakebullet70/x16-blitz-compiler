---
name: get-reads-with-getin
description: "FIXED in runtime build 142: GET# on a file opened on device 0 waited for a typed line. GET reads every channel with GETIN, INPUT# with CHRIN. On every device but the keyboard the two are the same code. A list or a number in GET uses the READ loop of the compiler"
metadata:
  type: project
---

`GETIN` and `CHRIN` differ on device 0 only. `GETIN` takes one key from the buffer, or gives 0 when no key is waiting.
`CHRIN` is the screen editor and waits for Return. On any other device `GETIN` jumps into `CHRIN`: `ngetin` and
`nbasin` in the KERNAL's `channelio.s`, the same bytes in the ROMs of R47, R48 and R49.

**Who uses which, the same as ROM BASIC:**

| statement | KERNAL call | on `OPEN 1,0` |
|---|---|---|
| `GET`, `GET#` | `GETIN` (`commands/get.asm`) | one key, or `""` |
| `INPUT#` | `CHRIN` (`x16_getchar.asm`) | a typed line, no `?` |
| `LINPUT#`, `BINPUT#` | `CHRIN` (`linput.asm`) | a typed line |

`INPUT` from the keyboard polls `GETIN` and shows the typed text itself.

**`GET#` has no test for the end of the file.** `CHKIN` clears `ST` before every read, so a test of `ST` between
`CHKIN` and the read never finds the end. Reading past the end gives `""` and an `ST` of 66, as in ROM BASIC.

**Cost:** 5 bytes of core, see [[gpc-core-page-cushion-below-gpbase]]. A program keeps its size. 9,000 `GET#5,X$` from a
file take 185 jiffies, 202 in build 141 and 355 in ROM BASIC.

**The trap in the test:** a program that waits for a key also takes the text an emulator types. Put the keys in the
KERNAL's buffer from the program, with the character in `$30C` and `SYS $FEC3`, and type nothing.

**Lists and numbers, compiler only:** `CommandGetBody` shares the loop of `READ` and `INPUT`, `CommandReadInputCommon` in
`read.asm`. A string compiles to `[get]` for each variable, a number to `[get]` and `VAL`. Every `[get]` does its own
`CHKIN`, so a list past the end of the file reads as separate `GET#` statements do. ROM BASIC does one `CHKIN` for each
statement, and its extra variables get `CHR$(13)`. `VAL` never raises an error, so a letter at `GET N` gives 0 where ROM
BASIC stops with `?SYNTAX ERROR`. The table is in `TODO.md`.

Related: [[read-from-a-closed-file-waits-for-the-keyboard]], [[cmd-and-the-two-channels]],
[[print-and-screen-drop-the-input-channel]].
