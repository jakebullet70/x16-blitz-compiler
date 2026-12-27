---
name: read-from-a-closed-file-waits-for-the-keyboard
description: "FIXED in runtime build 140, for 1.2.4: INPUT#, GET#, LINPUT# and BINPUT# on a file that is not open read the keyboard, so the program stood still. SetChannel asks LKUPLA in front of the statement"
metadata:
  type: project
---

The read routines call `CHKIN` and do not test its carry. When the file is not open, `CHKIN` fails and
the input stays on the keyboard, so `CHRIN` waits for a typed line. ROM BASIC stops with
`?FILE NOT OPEN ERROR`.

**The check is in `SetChannel`** (`commands/print/print.asm`), once for every statement that names a
channel. It calls the KERNAL's `LKUPLA` and raises `INPUT/OUTPUT ERROR` when the file is not in the
KERNAL's table. The address is that of the statement.

- **`LKUPLA` clears `ST`.** The compiler emits `[setchannel]` in front of the statement and again after it.
  The check runs only in front, where the channel to go back to is on the float stack and X is 0. A
  check after the statement clears the `ST` of a read while `CMD` is on.
- `CMD n` has X at `$FF`, like the `[setchannel]` after a statement, so it is not checked. The empty line or
  the text that `CMD` sends raises the error. `CMD n,;` sends nothing, and the next `PRINT` raises it.
- Channel 0 is the keyboard and the screen in GPC, and is not checked. ROM BASIC refuses it.
- An `OPEN` of a file that does not exist stays in the table, so reading the command channel to see whether
  a file exists works as in ROM BASIC.
- `PRINT#5,ST` prints 0, as in ROM BASIC. Build 139 prints the status of the statement before.

**Cost:** 19 bytes of core, see [[gpc-core-page-cushion-below-gpbase]]. A self-contained program keeps
its size. In jiffies, build 139 and 140:

| 9,000 or 3,000 statements | 139 | 140 | ROM BASIC |
|---|---|---|---|
| 9,000 `GET#5,X$` | 183 | 205 | 357 |
| 9,000 `PRINT#5,"A";` | 149 | 170 | 327 |
| 3,000 `PRINT#5` of 26 characters | 454 | 461 | 288 |
| 3,000 `LINPUT#5` of 26 characters | 400 | 403 | 416 |
| 3,000 `INPUT#5` of 26 characters | 846 | 852 | 327 |

**The trap in the test:** an emulator that gets its commands as typed text feeds the read, and the program
goes on as if nothing were wrong. Start the program with `-prg C.PRG -run` and type nothing.

**Still open, in `TODO.md`:** `GET#` on a file opened on device 0 waits for a typed line, and `CMD` stays on
after `PRINT#` and `INPUT#`.

Related: [[release-1-2-4-progress]], [[file-io-error-in-gpdo-key-loop]], [[error-address-is-codeptr-plus-y]],
[[print-and-screen-drop-the-input-channel]].
