---
name: cmd-and-the-two-channels
description: "FIXED in runtime build 141: CMD stayed on after PRINT# and INPUT#, and INPUT, LINPUT and GET read the CMD file instead of the keyboard. currentChannel is for PRINT, inputChannel for reads"
metadata:
  type: project
---

**Two channels in the runtime** (`commands/print/print.asm`):

- `currentChannel` is where `PRINT` goes. `CMD` sets it.
- `inputChannel` is where a read comes from: the channel of a `#` statement, and 0, the keyboard, everywhere else.

Up to build 140 `currentChannel` was both, so after `CMD 5` an `INPUT A$` read file 5 and gave an empty string.

**What ends `CMD`, measured in ROM BASIC and the same in build 141:**

| ends `CMD` | leaves it on |
|---|---|
| `PRINT#`, `INPUT#`, `GET#`, `LINPUT#`, `BINPUT#` on any channel | `INPUT` |
| `GET` and `LINPUT` from the keyboard | `CLS`, `COLOR`, `LOCATE`, `SCREEN`, `SLEEP`, `VPOKE` |
| `CLOSE` of the `CMD` file | `OPEN` and `CLOSE` of a file on the screen |

The compiler gives every `#` statement a 0 to go back to (`ChannelPrefix` in `genexec.asm`). `GET` and `LINPUT` clear
`currentChannel` in their handlers. `[getchannel]` is out of the runtime, see [[opcode-numbers-follow-handler-order]].

**Different from ROM BASIC, and left so:** `BLOAD`, `BSAVE`, `VLOAD`, and `OPEN` or `CLOSE` of another disk file stop the
output to the `CMD` file in ROM BASIC. GPC selects the channel for every character and keeps sending. `INPUT` under `CMD`
shows its `?` and the typed text on the screen.

**The trap in the test:** the emulator's `-echo` shows every character that goes through `CHROUT`, also those that go to
a file. Compare the bytes of the file on the PC. Reading the file back in ROM BASIC while `CMD` is still on gives one byte only.

**Cost:** 2 bytes of core, see [[gpc-core-page-cushion-below-gpbase]]. A program keeps its size and its speed.

Related: [[read-from-a-closed-file-waits-for-the-keyboard]], [[file-io-error-in-gpdo-key-loop]],
[[print-and-screen-drop-the-input-channel]].
