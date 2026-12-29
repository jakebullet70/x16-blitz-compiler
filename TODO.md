# TODO — Blitz-X16

Replaces the original `TODO.txt`, which was written against **R43** and predated everything R44 added
(sprites, ovals, tiles, `MOD`). This list is derived from **R49** and nothing on it is inherited on trust:

- the keyword set was decoded straight out of BASIC ROM bank 4 of `bin/x16emu/rom.bin` — 76 base
  keywords at `$C142`, then 81 extended ones in two blocks at `$C242` and `$C32C`;
- what the compiler can actually *compile* was read off the `.def` files
  (`source/compiler/source/generation/*.def` and `.../system-specific/x16/generation/*.def`);
- the gap between the two is below.

**63 of the 81 extended keywords compile today. 18 do not** — and every one of the 18 is a
deliberate rejection, not a gap. There is nothing left on the "worth implementing" list.

Tiers 1 to 4 are done. Every keyword below compiles, and every one is checked against the R49 ROM
rather than against a reading of the manual — which caught the manual being **wrong** about
`BVERIFY`'s signature, and then caught *this file* being wrong about `RESET` and `REBOOT`. `ST` was
added along the way: not one of the 81, but `LINPUT#` and `BINPUT#` are unusable without it.

**The extended keyword vector table is at `$C0A0` in BASIC ROM bank 4**, and it is C64 style, so
each of the 81 entries holds its handler's address *minus one*. 66 statements (`$CE80`-`$CEC1`) then
15 functions (which re-anchor at `$CED0`), and it ends exactly where the base keyword text begins at
`$C142`. That is the fact to start from next time a keyword's real behaviour is in doubt — it is how
the `RESET`/`REBOOT` mix-up below was found, and it beats reading the manual.

## How to decide whether a keyword is worth having

Not by the manual's **TYPE** column. That is a hint, not a rule: `LOAD` and `NEW` are both typed
*Command*, yet the manual documents using both from inside a running program. Triage on semantics instead:

> **Blitz compiles to a standalone binary. At runtime there is no BASIC program in memory, no editor
> and no interpreter.** A keyword that acts on the BASIC *environment* has nothing to act on. A keyword
> that drives the *hardware* is worth having.

That single test sorts all 40.

## Worth implementing — ALL DONE

### Tier 1 — DONE

`MOD` `$CEDE` · `OVAL` `$CEBF` · `RING` `$CEC0` · `POWEROFF` `$CEAD` · `REBOOT` `$CEAC`

- `MOD(<dividend>,<divisor>)` is the truncated remainder, so it takes the sign of the *dividend*.
  It leans on `Int32Divide`, which already computes a remainder and leaves it in `S[X]` — `DivideInt32`
  simply throws that half away. It also zeroes only the *mantissa* of `S[X]`, so the dividend's status
  byte (its sign) survives the divide untouched, which is exactly the sign a truncated remainder wants:
  there is no sign fixup in `MOD` at all. Checked against the R49 ROM across all four sign combinations
  — Blitz and stock BASIC agree exactly. The ROM caps `MOD` at 16-bit operands; ours is a full 32-bit
  remainder, a superset.
- `OVAL`/`RING` were the freebie predicted here: `GRAPH_draw_oval` takes the same bounding box and
  carry-as-fill flag that `GRAPH_draw_rect` does, so they reuse `GraphicsRectCoords` verbatim.
- `POWEROFF` is one I2C write to the SMC (`$42`), offset 1. `bench/run-bench.sh` no longer has to
  substitute `I2CPOKE 66,1,0`, so both benchmark columns now run identical source.
- `REBOOT` was **wrong**, and Tier 4 is what found it — it did the offset-2 SMC write, which is
  `RESET`'s job, so a compiled `REBOOT` hard reset the machine. See the bug below. This tier was
  written from an assumption about which keyword was which, and the assumption was backwards.

**A bug found and fixed on the way.** `GraphicsRectCoords` ended with `stz 8,x` / `stz 9,x`, commented
"zero rounding". At that point `X` is `X16_r1` (4), so those write to 12/13 — that is **r5**, which is
not an input to anything. The corner radius `GRAPH_draw_rect` reads is **r4** (10/11), at offset 6. So
`RECT` and `FRAME` had been handing the KERNAL an uninitialised corner radius all along.

### Tier 2 — DONE

`SPRITE` `$CEBB` · `SPRMEM` `$CEBC` · `MOVSPR` `$CEBD` · `TILE` · `TDATA` `$CEDC` · `TATTR` `$CEDD`

These write VERA directly, because unlike the audio keywords there is **no ROM layer to call**. The
KERNAL does have `sprite_set_image` and `sprite_set_position`, and neither is the right shape:
`sprite_set_position` only handles sprites 0-31 where `MOVSPR` takes 0-127, and `sprite_set_image`
converts pixel data out of host RAM where `SPRMEM` merely points a sprite at pixels already in VRAM.
BASIC writes the attributes itself and so do we.

**Optional parameters are read-modify-write, and that is a requirement, not a nicety.** The compiler
already had `OptionalParameterCompile`, which pushes **255** when its comma is missing; chaining it
gives "and the rest are optional", and 255 is out of range for every one of these fields (the widest
is a nibble), so the runtime reads it as *leave this one alone*. The manual's own example is why:

```BASIC
20 SPRMEM 1,1,$3000,1
30 SPRITE 1,3,0,0,3,3
```

`SPRITE` omits the colour depth. Defaulting it to 0 would silently undo the 8bpp `SPRMEM` set on the
line before.

**How they were verified.** Sprites are invisible to a text-diffing harness, so the test reads the
attributes *back* with `VPEEK` and compares against stock R49 running the identical program — 8
attribute bytes x several configurations, plus `PEEK($9F29)` for the sprite-layer enable, which is an
I/O register and not reachable by `VPEEK`. Every byte matches: z-depth, both flips, both size fields,
palette offset, the 17-bit pixel address, sprite 0 and sprite 127 (which is the one that exercises the
`$FC + 3 = $FF` carry in the attribute address), the negative-coordinate wrap (`MOVSPR 0,-1024,2048`
lands on 0, as the manual says it must), and preserve-on-omit. Identical VERA state means identical
rendering, which is as close as anything can get to proving a sprite is on the screen from inside a
program.

Two bugs found on the way, both mine, both caught by that comparison:

- `SpriteSetAddress` used `spriteTemp` as scratch, and `SPRMEM` computes an attribute byte into
  `spriteTemp` *before* calling it to find out where the byte goes. One byte of the pixel address came
  out as 0 instead of 9. It now has its own private scratch, and says so.
- `_SSACommon` was a cheap local branched into from another global's scope. 64tass `_locals` do not
  cross a global label — the same trap already documented in `x16_i2c.asm`.

### Tier 3 — DONE

`BLOAD` `BVLOAD` `VLOAD` `BSAVE` `BVERIFY` · `BANK` · `RPT$` · `LINPUT` `LINPUT#` `BINPUT#`

**The manual's `BVERIFY` signature is wrong.** It documents
`BVERIFY <filename>,<device>,<bank>,<start address>,<end address>` and that form is a hard
`?SYNTAX ERROR` in the R49 ROM — run it. It takes **four** arguments. BSAVE's signature looks to have
been copied by mistake, and four is what the KERNAL implies anyway: `LOAD` with `A=1` verifies and has
no end address at all, because the length of the file bounds the comparison. Every other signature
here was probed against the ROM rather than read off the manual, after that.

**`BANK` needed one line.** Its runtime handler had existed all along, and already read `$FF` as "ROM
bank not given" — exactly what `OptionalParameterCompile` pushes for a missing optional. It was only
ever missing its `.def` entry.

**`ST` had to be built first.** `LINPUT#` and `BINPUT#` report end-of-file through `ST`, and Blitz had
no `ST` — without it a read loop *cannot terminate*, because at EOF `LINPUT#` hands back an empty
string and that is indistinguishable from a blank line in the file. `ST` is not a keyword and never
gets tokenised: like `TI` and `TI$` it is a reserved CBM *name*, so it arrives at the compiler as an
ordinary identifier. `FindVariable` already had the mechanism for exactly this (it returns a fake
address with bit 7 of Y set, and `GetSetVariable` dispatches on the high byte) — `ST` is `$A0`
alongside TI's `$80` and TI$'s `$C0`. Two significant characters, as CBM has it, so `STATUS` is the
same name as `ST` and is reserved too, which is what stock does.

Checked against stock R49, byte for byte, and the interesting case is the one `ST` exists for:

| | blank line in the file | end of file |
|---|---|---|
| `LEN(A$)` | 0 | 1 |
| `ST` | **0** | **64** |

`BINPUT#` short-reads at EOF (asked for 20, got 3, `ST=64`), a custom `LINPUT#` delimiter works, and
`LINPUT` on the keyboard is the same P-code on channel 0 — channel 0 *is* the KERNAL's screen editor,
so the manual's warnings (an empty line comes back as one space, trailing spaces are lost) are the
editor's doing and we inherit them for free.

Two P-codes serve all three keywords. The channel is not their business: the `#` forms compile with
the `C:` (channel execute) prefix, which sets `currentChannel` around the command and puts it back —
exactly how `INPUT` and `INPUT#` already share one runtime.

### Tier 4 — DONE

`RESET` `$CE8F`

This was written up above as "a warm reset, where `REBOOT` is a cold one through the SMC", and as a
near-duplicate worth a couple of bytes. **Both halves of that were wrong**, and it is the reason the
keyword is worth having rather than a reason to skip it. The ROM (bank 4, vectors at `$C0A0`):

| keyword | handler | what it actually does |
|---|---|---|
| `POWEROFF` `$CEAD` | `$E7BC` | `ldy #1` → I²C write, SMC `$42`. Cuts the power. |
| `RESET` `$CE8F` | `$E7B8` | `ldy #2` → I²C write, SMC `$42`. The SMC asserts the reset **line** — a **hard** reset, the same as the physical reset switch. |
| `REBOOT` `$CEAC` | `$E6EF` | `jmp ($FFFC)` — a **soft** reset. No hardware is reset at all; the KERNAL just starts again through its own reset vector. |

They are the exact opposite way round from the claim, and the three keywords are genuinely three
different things. The manual agrees with the ROM on all three ("*RESET … instructs the SMC to assert
the reset line … a hard reset*", "*REBOOT … a software reset … by calling the ROM reset vector*") — so
for once the manual was right and this file was wrong. All three now live in `machine.asm`, which
leaves `x16_i2c.asm` holding only `I2CPEEK`/`I2CPOKE`, as its name says.

**`REBOOT` cannot be written the way BASIC writes it, and cannot be written naively either.** BASIC
copies a six byte stub (`stz $01` / `jmp ($FFFC)`) to `$0100` and jumps to *that*, because it is the
ROM it is banking away — `stz $01` executed in place would pull BASIC out from under its own program
counter. We run from RAM, so the two instructions can stand where they are.

But the `stz` itself is not optional, and that is the interesting part: **`$C000-$FFFF` is banked, and
only bank 0 has a real reset vector.** Bank 4 — the bank a compiled Blitz program is running under,
measured, not assumed (`PRINT PEEK(1)` gives `4`, under Blitz *and* under stock) — has `$AA` filler at
`$FFFA-$FFFF`. Bank 4 gets away with that because its `$FF00` page is a table of trampolines into
bank 0, which is also why every KERNAL call in the runtime works without ever touching `$01`.

Proved rather than argued: built once with the `stz` commented out, and `REBOOT` breaks straight into
the machine-language monitor at **`PC = $AAAB`**, with `RO 04` in the register dump. That negative test
is doing real work — `RESET` and `REBOOT` are observationally *identical* from outside (both reboot the
machine), so it is the only thing that distinguishes "`REBOOT` really does take the `$FFFC` path" from
"`REBOOT` is still quietly doing an SMC write". An SMC write would have rebooted with or without the
`stz`.

Both are byte-for-byte conformant with stock R49: the program prints its marker, and then the whole
KERNAL boot banner is printed a second time.

## Rejected (16) — nothing for them to act on

`MON` `DOS` `OLD` `GEOS` `TEST` `CODEX` `BOOT` `KEYMAP` `MENU` `REN` `HELP` `EXEC` `EDIT` `BASLOAD`
`HBLOAD` `BANNER`

These drive the editor, the monitor, the DOS shell or the BASIC program text — none of which exist in a
compiled binary. Same reasoning retires `LIST` `NEW` `RUN` `CONT` `CLR` from the base set. (`HBLOAD` and
`BANNER` have no manual entry at all; `BASLOAD` is a development-time loader.)

## `POINTER` / `STRPTR` — CLOSED, not undecided

Both hand back the address of a BASIC variable or string, and Blitz lays variables out its own way at
compile time. `source/drive/POINTER.PRG` makes the mismatch concrete: it treats the result as a CBM
`[len, ptr-lo, ptr-hi]` descriptor and walks it, and Blitz stores `[MaxLen][Control][ActLen][Data]` —
a different shape — so that walk reads garbage whatever address is returned. **There is no address
Blitz can hand back that makes an existing descriptor-walking program behave.**

Both tokens are *recognised* by `x16_unary.def`, so tokenised BASIC using them still loads and
round-trips, and both route to `UnsupportedCompile`, which raises `NOT IMPLEMENTED @ <line>`. That is
the answer, and it is a deliberate fail-loud one: emitting *some* address would compile and then read
the wrong memory.

**And the need they were parked against is met.** `GP.STRPTR` returns Blitz's own block address with
the layout documented, which is the only variant with clean semantics — and it is now load-bearing:
`STRCASE.INC.BL` is built on it, as `SORT.INC.BL` is on `GP.ARRPTR`. Nothing is waiting on a decision
here.

## Library renames — DONE in the GPB-MODS-TESTING working copy, 06/09/26

Both renames are in `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/`, tokenised, compiled and run. **The rest of the tree
still says the old names**: root `GPC-BASIC/`, `GPC-BASIC-TOOLS-SRC/editor`, `GPC-BASIC-TOOLS-SRC/GPC-HELP`,
`GPC-BASIC-TOOLS-SRC/color-test`, `GP-BASIC.md` and `GP-BASIC.GLOBALS.md`, the `HELP-TXT` entries GPB.HELP reads,
three readmes and `color-demo.bat`. Copy the working copy over the root modules and sweep the callers
in one pass; the two naming decisions below are already taken.

**Proven by running it, not by reading it.** `source/drive/GPBTRN.BASL` builds the renamed modules the
way `GPBMODS` does — the library in bank 4 behind `SHIM.GUIBANK`'s shims — and pushes its keys through
`kbdbuf_put`. `THEME.SELECT` fills the palette and `THEME.NEXT` still falls into it; `GUI.INPUT`
comes back with `GUI.TEXT$` = `GPC` and `GUI.OK` 1 on RETURN, and puts `KEEP ME` back with
`GUI.OK` 0 on ESC. **The rename costs no p-code**: `GPBMODS` compiles to the same `OK CODE 19730
FREE 5888`. It costs 4 bytes of tokenised source, which leaves 779 under BASLOAD's 38,655.
It needs the renamed modules copied into `source/drive/`, so run it after the sweep, not before.

### `GUI.TEXT` should be `GUI.INPUT` — DONE here, AND ITS STRING MOVED WITH IT

It asks for a line of text and gives it back; `GUI.TEXT` reads like it draws some. Every caller and
every shim in `SHIM.GUIBANK.INC.BL` changes with it. Nothing depends on the old name outside this repo.

**The routine's own in/out string was already `GUI.INPUT$`, so the obvious rename does not compile.**
BASLOAD will not have a label and a variable of one name, and the `$` does not separate them, so a
`GUI.INPUT:` label beside `GUI.INPUT$` is `DUPLICATE SYMBOL` — the trap `GUI.LISTBOX.FOOT$` fell
into. **The two names were swapped**: the routine is `GUI.INPUT`, the string it edits is `GUI.TEXT$`.
That name was free, being mentioned only in the comment explaining why the string was not called
that, and the comment now states the real rule instead. `GUI.TEXT.FIELD` and `GUI.TEXT.BODY` follow
the label; `GPBMODS`'s row handler `GMX.D.TEXT` became `GMX.D.INPUT`.

### `THEME.LOAD` should be `THEME.SELECT` — DONE here. The array-taking `THEME.LOAD` is not written

`THEME.LOAD` does not load anything. It takes a number in `THEME.ID` and picks one of five built-in
palettes, which is selecting. Rename it `THEME.SELECT` and the name is free for the routine that is
actually missing: **install a caller's array of seven packed attributes as the custom theme.**

    DIM MY.THEME(6)
    MY.THEME(THEME.PAGE) = 6 * 16 + 6
    ...
    GOSUB THEME.LOAD          ' copies it into THEME.CLR, sets THEME.ID to 4

That closes the loop `GPC-BASIC-TOOLS-SRC/color-test` leaves open: it prints seven `THEME.CLR` assignment lines
to paste back into this file by hand. With an array-taking `THEME.LOAD` a program can carry a scheme
as data — and an array saves and loads like any other, which is the whole reason themes are data and
not keywords.

**The rename is not a search and replace.** The five branch labels share the prefix —
`THEME.LOAD.X16` `.DARK` `.LIGHT` `.GRAY` `.CUSTOM`, plus `.BODY` in the `GPB-MODS-TESTING`
variant — so a blind swap renames them too and then the new `THEME.LOAD` collides with the family it
just created. Rename the branches to `THEME.SELECT.*` in the same pass, which is what was done
here. Counted 2026-09-06,
excluding `TODO.md` and the `source/drive/` mirror: **72 bare `THEME.LOAD` references, 131 including the
label family**, across the library, six samples, `GP-BASIC.md` and `GP-BASIC.GLOBALS.md`.
`SHIM.GUIBANK.INC.BL` carries a shim, as it does for `GUI.INPUT`.

**The drift between the five copies of `THEME.INC.BL` was one line** — the `GPB-MODS-TESTING`
variant's `.BODY` suffix, which its banked build needs. The other four are identical, so the sweep
is a copy plus that one suffix.

Two decisions to take at the keyboard:

- **What `THEME.RESET` means once a custom definition exists.** It sends `CUSTOM` back to `X16`
  today because `CUSTOM` has no values of its own. If `THEME.LOAD` gives it some, reset should
  arguably go back to *those*, which costs a second seven-slot array to hold them.
- **Whether the input array is the caller's or the module's.** `THEME.CLR` is `DIM`med by the module
  and callers are told not to touch it; a second array with the opposite rule is a trap unless the
  header is explicit about which is which.

## Bugs

### Errors X16 BASIC raises and GPC does not -- OPEN, raised 2026-12-26

GPC runs on past each of these. Measured on R49 with one program each.

| statement | X16 BASIC |
|---|---|
| `X$=CHR$(300)` | `?ILLEGAL QUANTITY ERROR` |
| `Z=NOT 70000` | `?ILLEGAL QUANTITY ERROR` |
| `Z=EXP(999)` | `?OVERFLOW ERROR` |

### `READ` of a number takes text in `DATA` as 0 -- FIXED 2026-12-29, raised 2026-12-26

`READ A` with `DATA ABC` gave 0, and with `DATA 12AB` 12. X16 BASIC stops with `?SYNTAX ERROR` in the `DATA` line.
Runtime build 144 stops with `SYNTAX ERROR` too, and the address after the `@` is in the `DATA` line.

Spaces inside a number count for nothing, as in X16 BASIC. `DATA 1 2` is 12 and `DATA - 5` is -5. They were 1 and 0.
`VAL`, `INPUT` and `INPUT#` have the same reading of a number, so `VAL("1 2")` is 12.

GPC still takes `DATA "5"` and `DATA -$10`, which X16 BASIC refuses.

### `INPUT` of a number takes text as 0 -- FIXED 2026-12-29, raised 2026-12-29

Text typed for a number gave 0. X16 BASIC prints `?REDO FROM START` and starts the whole `INPUT` again, with its prompt
and its first variable. Runtime build 145 does the same. `INPUT#` of text into a number gave 0 too. It now stops with
`BAD VALUE`, where X16 BASIC has `?FILE DATA ERROR`. A colon ends a number, so `12:30` is 12 in both.

`[input.start]` is now the first code of the statement, before the prompt, and it keeps the place to go back to. All of
`INPUT` runs from bank 1. That makes the core a page shorter, and a self-contained program has 256 bytes more.

One difference stays. RETURN alone gives 0 or `""`. X16 BASIC keeps the old value.

### `1.2.3` is read as 1, and `1E2.5` as a large number -- FIXED 2026-12-29, raised 2026-12-29

A second decimal point dropped the fraction, and a decimal point in an exponent counted as a digit. `VAL("1.2.3")` is
now 1.2 and `VAL("1E2.5")` 100, as in X16 BASIC. `PRINT 1.2.3` prints `1.2` and `.3` in both. `tofloat.asm` serves the
compiler and the runtime.

### `CMD` stays on after `PRINT#` and `INPUT#` -- FIXED 2026-12-27, raised 2026-12-27

In X16 BASIC `PRINT#`, `INPUT#`, `GET#`, `LINPUT#` and `BINPUT#` end `CMD`, and the next `PRINT` goes to the screen.
In GPC the next `PRINT` still went to the file, because the statement put the channel of `CMD` back. `ChannelPrefix`
in `genexec.asm` now compiles a 0 there. `[getchannel]` is gone, so `RT_ABI` is 26.

### `INPUT`, `LINPUT` and `GET` do not read the keyboard while `CMD` is on -- FIXED 2026-12-27, raised 2026-12-27

After `CMD 5` they read from file 5, and the variable stayed empty. The runtime now keeps the channel for reads in
`inputChannel` and the channel for `PRINT` in `currentChannel`, and `CMD` sets only the second one. `GET` and `LINPUT`
end `CMD` and `INPUT` does not, as in X16 BASIC.

Two differences stay. `INPUT` shows its `?` on the screen while `CMD` is on, and X16 BASIC shows none. A `BLOAD`,
`BSAVE`, `VLOAD`, or an `OPEN` or `CLOSE` of another disk file stops the output to the file in X16 BASIC and not in GPC.

### `GET` takes one string variable only -- FIXED 2026-12-29, raised 2026-12-27

`GET A$,B$` stopped with `SYNTAX ERROR` when the program got there, and `GET N` did not compile. `GET` and `GET#` now
take a list of string and number variables, as in X16 BASIC. `CommandGetBody` in `get.asm` uses the loop of `READ` and
`INPUT`, `CommandReadInputCommon` in `read.asm`. A number is the `VAL` of the character. The runtime is not changed.

Four differences stay. Measured on R49 with one program each.

| case | X16 BASIC | GPC |
|---|---|---|
| `GET N` and a letter, a quote or Return | `?SYNTAX ERROR` | 0 |
| `GET N` and a comma or a colon | 0 and `?EXTRA IGNORED` | 0 |
| `GET N,M` and a comma, then 7 | 0 and 0 | 0 and 7 |
| `GET#5,A$,B$` past the end of the file | `CHR$(13)` in each extra variable, `ST` is 64 | `""`, `ST` is 66 |

### `GET#` from the keyboard device waits for a line -- FIXED 2026-12-27, raised 2026-12-26

`OPEN 1,0:GET#1,X$` gives an empty string in X16 BASIC when no key is waiting. GPC read the channel with `CHRIN`,
which waits until a line is typed. `GET` now reads every channel with `GETIN`, as X16 BASIC does. `INPUT#`, `LINPUT#`
and `BINPUT#` from the keyboard device take a typed line in both.

### `CMD 5` with nothing after it sends no empty line -- FIXED 2026-12-27, raised 2026-12-26

X16 BASIC sends an empty line to the file. `CommandCMD` in `x16_cmd.asm` called the `PRINT` code only when a comma
followed. It now asks for a comma or the end of the statement, with `CheckChannelComma` in `genexec.asm`, and
always calls the `PRINT` code. `CMD 5` with channel 5 not open stops at the `CMD`, no longer at the next `PRINT`,
and `CMD 5;` is a syntax error as in X16 BASIC. The runtime is not changed.

### `PRINT#5` with nothing after it is a syntax error -- FIXED 2026-12-26, raised 2026-12-26

The compiler asked for a comma after every channel, so it reported `1 STATEMENT NOT COMPILED` and the program
stopped there with `SYNTAX ERROR`. `CheckChannelComma` in `genexec.asm` leaves the comma out when the statement ends
at the channel, and `PRINT#5` sends an empty line as in X16 BASIC. `INPUT#5`, `GET#5`, `LINPUT#5` and `BINPUT#5`
with nothing after them are still syntax errors, as in X16 BASIC. The runtime is not changed.

### Reading a file that is not open waits for the keyboard -- FIXED 2026-12-26, raised 2026-12-26

`INPUT#`, `GET#`, `LINPUT#` and `BINPUT#` on a file that was never opened, or that is closed, read the keyboard,
so the program stood still. Runtime build 140 stops with `INPUT/OUTPUT ERROR` and the address of the statement.

`docs/memory/read-from-a-closed-file-waits-for-the-keyboard.md` has the details.

### An error names the wrong line -- FIXED 2026-12-26, raised 2026-12-26

Nine kinds of statement raised an error while Y was not the instruction pointer, so the address after the `@` was
not theirs and `GPC.ERR` could name another line. `OUT OF MEMORY` in a `DIM` was the first one found.
Runtime build 139 gives each of them the address of its own statement.

`docs/memory/error-address-is-codeptr-plus-y.md` has the list and the test.

### An array used while its DIM has not run -- FIXED 2026-12-26, raised 2026-12-26

`IF BIG THEN DIM A(100)` and then `A(5)=1` with `BIG` 0 stopped with `BAD ARRAY INDEX`, or wrote over
other variables with no error. Runtime build 138 creates an array 0..10 at its first use, as X16 BASIC
does. The limit of 32 arrays with no `DIM` is gone.

`docs/memory/second-dim-and-clr.md` has the details.

### A second DIM of the same array raises no error — FIXED 2026-12-26, raised 2026-10-04

Runtime build 137 raises `ARRAY REDEFINED` when a `DIM` runs on an array that is already
dimensioned. See `docs/memory/second-dim-and-clr.md`.

### BASLOAD variable names: one pool per kind — FIXED 2026-10-06

BASLOAD gives every variable a one- or two-character name. The first character is `A` to `Z` or
one of `[ \ ] ^ _`, and the second is `0` to `9` or `A` to `Z`, less the reserved pairs. That is
about 1,135 names a pool.

BASLOAD-GPC keys a variable by its name plus the sigil and `(` it was written with. Each of the
six kinds, `N`, `N%`, `N$`, `N(`, `N%(` and `N$(`, draws from its own pool. GPC keeps the six apart
by type bits. `TI$` and `DA$` are reserved keys. Trap: `N% (1)` with a space is a scalar's key.

The SYM file records `PR$(`, not `PR`. GP.ASM `{VAR}` appends the sigil before its lookup
(`gpasmcode.asm`).

Past the end of a pool, BASLOAD stops with OUT OF VARIABLE NAMES. The fix is in
`BASLOAD-GPC/src/symbol.inc`. `build/stock` stays pristine upstream.

A program that uses a name starting `[ \ ] ^ _` does not run in ROM BASIC.

### `SLEEP` waits one tick less than X16 BASIC, and Ctrl+C does not end it -- FIXED 2026-12-29, raised 2026-09-24

`SLEEP n` waited n ticks of the 60 Hz clock, and `SLEEP 0` and a bare `SLEEP` did not wait. X16 BASIC waits n+1, and it
stops inside the wait on Ctrl+C. Runtime build 143 does both. `XCommandSleep`
(`source/runtime/source/system-specific/x16/commands/x16_sleep.asm`) counts the changes of the clock, and it calls
`XCheckStop` while it waits. The error names the line of the `SLEEP`.

**A bare `SLEEP` is the frame wait.** One tick is one VSYNC. `SLEEP 1` waits for two.

One difference stays. X16 BASIC stops with `?ILLEGAL QUANTITY ERROR` below 0 and above 65535. GPC takes a negative
number without its sign, and the low 16 bits of a larger one.

**Trap:** `SLEEP` never returns under headless `-testbench`. The clock does not advance without the VERA VSYNC interrupt.


### `GP.FN` on a string-returning verb aliases — FIXED 2026-09-13, found 2026-09-08

Two `GP.FN` calls on the **same** verb, with nothing between them in one expression, both read that
verb's single `RETURNS` variable, so both terms came out as the second call's answer:
`PRINT GP.FN(STR.UCASE, D$) + GP.FN(STR.UCASE, E$)` printed `TWOTWO`. A string term is a reference,
and two calls left two references to one variable.

**Fix, at the call site.** `GPFNCompile` (`source/compiler/source/commands/gpdefproc.asm`) follows the
`RETURNS` read of a string verb with `""` and a concatenation, which copies the value into a temporary;
`.fnsave` keeps that temporary clear of the next call. 3 bytes of p-code on each string `GP.FN`, none on
a numeric one, no runtime change. `GPC.BIN` grew 21 bytes.

**Verified** with a test program compiled by the old and the new `GPC.BIN`. The old printed `TWO!TWO!`
for two calls on one verb and `-1` for `GP.FN(TAG,"A") = GP.FN(TAG,"B")`; the new prints `ONE!TWO!` and
`0`. Nested calls, assignment, a numeric verb and `+ "-" +` are unchanged. The `gpctest.py` quick tier
passes with every object identical, since GPBMODS has no string `GP.FN`. See
`docs/memory/gp-fn-string-returns-aliases.md`.

### A RETIRED KEYWORD COMPILES CLEAN AND EXPLODES AT RUN TIME — FIXED 2026-09-03

Retiring a keyword is now routine — `GP.SORT`, the five in-place string statements, `GP.STASH` and
`GP.RESTR` have all left the block for `GP.ASM` modules. **Every caller left behind compiles without
a word of complaint and throws `SYNTAX ERROR` at run time, at whatever moment it is first reached.**

`errorhandler.asm` arms `deferErrors` while a statement compiles, and a SYNTAX error does not abort:
the statement is rolled back and replaced with a runtime throw-stub. That is right for a mistyped
line in a program you are editing. It is exactly wrong for a keyword that no longer exists, because
there is nothing to retype — the source is *stale*, the whole file is affected, and the compile that
should have said so says `OK CODE` instead.

**It cost two hours on 1st September 2026 and it was not even a new bug both times.** Merging
`feature/shrink-gp-block` into the editor branch left `GUI.INC.BL` calling `GP.STASH` / `GP.RESTR`
(the file lives only on the editor branch, so the shrink work never saw it) and the editor's
self-check died with `SYNTAX ERROR @ $0ED9` — an address, no line, no name, in a section that had
nothing to do with the stash. Building the *previous* compiler in a worktree and running the *same*
source through it was what proved the compiler had changed under the source, and only then did
grepping for the retired keywords find it. `SCREEN.EXP.BL` had been broken the same way since
`15d90eb` and nobody noticed, because nothing rebuilds an example.

**THE FIX, in `compiler.asm`: a token with no generator raises NOT IMPLEMENTED instead of
deferring.** Getting to that point means the first character was a TOKEN (>= $80, so the tokeniser
knew the word) and no generator claimed it. A *misspelling* cannot arrive that way — it is ASCII and
goes to `_MCLCheckAssignment` — so the two cases were always separable and only ever shared a label.
The new `_MCLNoHandler` sits beside the old `_MCLSyntax`, which keeps deferring for the genuine-typo
path. Only `ErrorV_syntax` is deferrable (`errorhandler.asm` matches on the message pointer), so
**naming a different error is the whole mechanism of the abort**. NOT IMPLEMENTED rather than SYNTAX
for the reason `UnsupportedCompile` already gives in `gensupport.asm`: the word is valid BASIC, so
blaming the spelling sends the reader looking in the wrong place. Cost: 3 bytes of compiler.

Proved both ways on a four-line program using the retired `GP.SORT` token (`#TOKEN GP.SORT 52847`):
the pre-fix compiler said `OK CODE 36 FREE 22016` and wrote an object; the fixed one says
**`NOT IMPLEMENTED @ 2`** and writes nothing. Line 2 is the `GP.SORT`.

**Item 2 of the original three — "something has to compile the examples" — is NOT done and has
moved to its own entry under Build / infrastructure.** It is test coverage, not this defect.

**DONE earlier — `source/common-scripts/deferscan.py`.** Walks a compiled object's p-code by real
   instruction size and reports every `.deferror` (token 234) with its source line, read out of the
   `M.<name>` debug map. A naive byte search cannot do this: `$EA` occurs inside `.word` operands and
   strings, so the walk has to step properly, and it fails loudly rather than guessing if it ever
   desynchronises. Exit 1 means it found something.

       python source/common-scripts/deferscan.py C.EDITOR.PRG 15095 M.EDITOR

   Validated against a known-bad object (the editor before the `GP.STASH` fix: three hits, one of
   them the `$0B82` that actually fired) and known-good ones. Running it over every example is what
   the `make` target in item 2 should do.

**Until then: after retiring ANY keyword, grep the whole tree for it — `GPC-BASIC`, `samples`, AND
`source/drive`.** **Re-checked 2026-09-02 and the tracked tree is CLEAN**: every remaining mention of a
retired token in `source/drive/GPC.ERR.BASL`, `source/drive/GPB.INC.BL` and `source/drive/STRCASE.INC.BL` is inside
a comment, not a statement -- `GPC.ERR.BASL` moved to `STRCASE.INC.BL` in `51bff2c`. The stale copies
under `source/drive/samples/editor/GPC-BASIC/` are UNTRACKED build output (`make samples` wipes and
re-copies that whole tree from `GPC-BASIC-TOOLS-SRC/`), so they are a local leftover, not a repo problem. Sweep
excluding comment lines or it reads as broken when it is not:

    grep -vE '^\s*(##|REM(\s|$))' <file> | grep -E 'GP\.(SORT|STASH|RESTR|UPPER|LOWER|L?TRIM)'

### `GP.FILL` converted its glyph in ISO mode, where converting is wrong — FIXED 2026-09-03

`GP.PRINTAT` tests bit 6 of `X16_EditorMode` (`$0372`) and skips `GPDrawPet2Scr` when it is set,
because in ISO mode the byte already *is* the tile index. **`GP.FILL` does not test it.** It converts
unconditionally, once, before its loop.

The runtime's own comment excuses that: `$20` is a fixed point of the offset table, so a space fill —
padding and blanking, which is all the library does — is right in both modes. That held until
`GUI.FRAME` filled non-space glyphs, and then the editor had to park its six frame tiles at `$C0-$C5`
and ask for them 64 lower to cancel a conversion nobody wanted. The bias was real, undocumented
anywhere a caller would meet it, and cost a day to find. `GUI.FRAME` is a `GP.BOX` now, so the last
live case is gone — but the trap is still armed for the next caller who fills anything but a space.

**The fix is the same five bytes `GP.PRINTAT` pays**, and cheaper here: the test goes *above* the
loop, next to the single existing `jsr GPDrawPet2Scr`, so it costs nothing per cell.

    lda     NSMantissa0+4
    bit     X16_EditorMode          ; bit 6 -> V, and BIT leaves A alone
    bvs     _CGFRaw                 ; in ISO mode the byte already IS the tile index
    jsr     GPDrawPet2Scr
    _CGFRaw:
    sta     gpdChar

**Done exactly as written above, and THE FIVE BYTES WERE FREE.** The worry was alignment: `GP.FILL`
is in the GP block, which is page-aligned and all-or-nothing, so five bytes cost either nothing or
**512** (object + workspace floor both) depending on which side of `ObjectBase` they land. `genrtimage`
reports **image 13311 bytes, GPBase $3800, ObjectBase $3c00** both before and after — identical, so
they fell inside the existing slack. That is the measurement to repeat before the next GP-block
addition; do not assume the slack is still there.

**The caller sweep came out as predicted.** Every `GP.FILL` in `GPC-BASIC`, `samples` and `source/drive`
fills a space — literal `32`, `ASC(" ")`, or one of `GUI.SPACE` / `LINEINPUT.SPACE` /
`MENUVERT.SPACE`, and all three of those are `#DEFINE`d to 32. $20 is a fixed point of the offset
table, so none of them can change behaviour. The only non-space fills are `SCREEN.EXP.BL` (160, 166),
which never sets the ISO flag and so is correct either way. Nothing in the tree was compensating for
the old bias any more — the editor stopped when `GUI.FRAME` became a `GP.BOX`.

### `AND`/`OR` leaked the top half of an out-of-range operand — FIXED

`AND` and `OR` are 16-bit operations here, as they are in stock — but `AndOrCommon` reached
`GetInteger16Bit` directly, and that only ever touches `Mantissa0/1`. `Mantissa2/3` kept the top half
of the left operand and rode straight through into the result:

| | GPC (was) | as hex | truth |
| --- | --- | --- | --- |
| `4294967295 AND 0` | `4294901760` | `$FFFF0000` | `0` |
| `2147483647 AND 0` | `2147418112` | `$7FFF0000` | `0` |
| `70000 AND -1` | `70000` | `$00011170` | `70000` is out of range |
| `65535 AND 0` | `0` | `$00000000` | correct, by luck — nothing above 16 bits |

**Stock does not compute a wrong answer here, it refuses.** Measured against R49: an operand outside
`-32768..32767` raises `?ILLEGAL QUANTITY ERROR`, so masking the high bytes off would have been the
wrong repair. `AndOrGet16` now truncates to an integer and range checks before converting, raising
`OUT OF RANGE` (GPC's spelling of the same refusal — what `MID$` and `SQR` already raise). The check
must happen on the **magnitude, before the two's complement conversion**: afterwards `-32768` and
`-40000` both leave a high byte with bit 7 set and cannot be told apart.

Verified case by case against stock — every value stock accepts, GPC accepts with the same result;
every value stock rejects, GPC now rejects:

| | stock R49 | GPC |
| --- | --- | --- |
| `32767 AND -1` | `32767` | `32767` |
| `-32768 AND -1` | `-32768` | `-32768` |
| `3.7 AND -1` | `3` | `3` |
| `32768 AND -1` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |
| `65535 AND -1` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |
| `65536 AND -1` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |
| `-32769 AND -1` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |
| `70000 AND -1` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |
| `-1 OR 32768` | `?ILLEGAL QUANTITY` | `OUT OF RANGE` |

**Why no suite caught it, and why MD5 did not.** `source/drive/MD5` needs 32-bit bitwise ops and gets them
by splitting every value into 16-bit halves — `FNUW(FNSW(XH) AND FNSW(YH))` at line 3320 — so it
never hands `AND` anything above 16 bits and never touched the broken path. That is worth remembering
before assuming MD5's green tick covers the bitwise operators: it covers exactly the 16-bit case.

### `FOR I%` compiled and then ran wrong — FIXED by rejecting it, as stock does

`FOR` with an integer index compiled here and silently produced wrong values:

```basic
FOR I%=2 TO -2 STEP -1 : PRINT I%; : NEXT
```

printed `2 1 0 1 2` — the magnitudes — and left `I%` at `3` rather than `-3`. The trip *count* was
always right, because `NEXT` compares the float in the frame, so it was a silent wrong answer rather
than a crash, and no positive-only loop could expose it (magnitude == value there).

Half a feature. The compiler detected `NSSIInt16` and flagged bit 15 of the reference; the runtime's
`FOR` recorded it at frame offset 4 bit 7 — and **nothing ever read that bit back**. `next.asm` tested
only bit 6 (the optimised path) and then did an unconditional six-byte `ReadFloatZTemp0Sub` /
`WriteFloatZTemp0Sub`, so `NEXT` left a raw sign-magnitude iFloat32 in a two-byte slot while every
later read took those two bytes as two's complement.

**Stock X16 BASIC does not allow an integer loop index at all** — `FOR I%=1 TO 10` is `?SYNTAX ERROR`
there — so the fix is to reject it rather than finish it. `CommandFOR` masked `NSSTypeMask` ($40)
alone, which only tests float-vs-string; it now masks `NSSTypeMask|NSSIInt16` ($60). The error defers
to runtime through the existing `DeferStatementToRuntime` stub, so a program only fails when the line
is actually reached — which is what the interpreter does too:

| | stock R49 | GPC |
| --- | --- | --- |
| `20 FOR I%=2 TO -2 STEP -1` | `?SYNTAX ERROR IN 20` | `SYNTAX ERROR @ $0014` → line 20 |

**Nothing is lost by rejecting it.** Benchmarked compiled over 20,000 iterations (jiffies), an int16
index is *not* faster than a float one — the earlier claim in the notes that it was "marginally
slower" was reasoned from the code and is also wrong; it is a wash either way:

| | `FOR I` | `FOR I%` |
| --- | --- | --- |
| empty loop, ascending | 65 | 65 |
| body reads the index | 261 | 257 |
| descending (never optimised) | 175 | 174 |

And no program written for stock could contain one — a grep of every `.bas`/`.BASL` in `GPC-BASIC-TOOLS-SRC/`,
`source/drive/` and `source/` found zero. Use `%` to shrink arrays (`DIM A%(n)` really is two bytes an
element), not to speed up a loop.

Verified against stock: `FOR I=1 TO N% STEP S%`, an `%` inside the body, `DIM A%()`, `STEP 0`, plain
`K%=-22` and nested loops all still match exactly. The runtime's bit-15/bit-7 plumbing is left in
place with the masking that already neutralises it, so a stale object file that still sets the bit
stores a flag nothing acts on rather than a bogus address.

**A latent second defect is now unreachable but still there.** `AllocateBytesForType`
(`compiler/storage/create.asm`) reads the type from **A**, but its only scalar caller
`GetReferenceTerm` reaches the call with A = 0 — so its `ldx #2` branch is dead and *every* scalar,
including `%` and `$`, gets 6 bytes. That over-allocation is the only reason the `FOR I%` bug
corrupted no memory. If anyone ever corrects that caller, re-check this: int scalars would drop to 2
bytes and any remaining six-byte write into one would overwrite the next variable.

### READ/INPUT kept the leading spaces stock BASIC strips — FIXED

Turned up while differentially testing `OPEN` on a missing file. The standard idiom

```basic
OPEN 15,8,15 : INPUT#15,EN,EM$,ET,ES
```

gave `EM$ = " FILE NOT FOUND"` under GPC and `"FILE NOT FOUND"` under stock, because the drive really
does send a space after the comma — the raw `GET#15` byte dump is identical both ways. So any program
testing `EM$="FILE NOT FOUND"` silently failed.

Not specific to the error channel: `GetStringToBuffer` in `commands/read.asm` is shared by
`READ`/`DATA`, `INPUT` and `INPUT#`, and its "skip all leading spaces" loop did

```asm
    cmp     #' '
    bcs     _RBNoSpace
```

`cmp` sets carry when A **equals** the operand, so a space took the exit branch — the loop only ever
skipped the control characters below `$20`. `cmp #' '+1` makes `bcs` mean "greater than a space",
which is what the comment always claimed. Numeric fields were already right; they go through
`val.asm`, which does its own skipping.

Verified against stock R49 with a fixture whose fields carry leading and trailing spaces
(`A, HELLO ,  C` on one line, two space-padded numbers on the next):

| | before | after (= stock) |
| --- | --- | --- |
| `INPUT#1,A$,B$,C$` | `[A][ HELLO ][  C]` — 1/7/3 | `[A][HELLO ][C]` — 1/6/1 |
| `READ A$,B$,C$` | `[A][ HELLO ][  C]` — 1/7/3 | `[A][HELLO ][C]` — 1/6/1 |
| `INPUT#15,EN,EM$` | `62/ FILE NOT FOUND` | `62/FILE NOT FOUND` |

Trailing spaces are kept, by both — that is also what stock does. All six compiler-runtime suites,
the ifloat32 suite and the MD5 end-to-end still pass.

`OPEN` on a missing file itself is **correct** and was never a bug: stock lets the `OPEN` succeed,
reports the failure only on the DOS command channel, leaves `ST` at 64, and gives `ST`=66 with an
empty string on the first `GET#`. GPC matches it exactly.

### A runtime error named the line AFTER the one that failed — FIXED

Found by the GPC.ERR pass above, and it was the runtime's fault, not the decoder's. `NXCommand`
consumes the opcode (`iny`) **before** `jmp (VectorTable,x)`, so on entry to a handler `codePtr + Y`
already points *past* that handler's own instruction. `RuntimeErrorHandler` reports `codePtr + Y`.
So any error raised during a command's **execution** — rather than while its arguments are being
evaluated — reported one byte too far.

That only crosses a line boundary when the failing opcode is the **last one on its line** — which is
a one-statement line, i.e. how most BASIC is written. Measured before the fix:

| faulting statement | reported | GPC.ERR said |
|---|---|---|
| `RETURN` with no `GOSUB` on line 110 | `STRUCTURE IMBALANCE @ $005D` | line **120** |
| a failing `BLOAD` on line 110 | `INPUT/OUTPUT ERROR @ $006D` | line **120** |

`$005D` and `$006D` are *exactly* line 120's first byte in those maps. The worst part was the
wording: an address that lands on a line start is an exact hit, so GPC.ERR printed the confident
"IS **ON** BASIC LINE 120" rather than "ON/NEAR". It read as certain and was wrong.

`READ A,B,C` running out of data was **right** all along, and that is the tell: it fails on the second
of three ops, so the over-advanced address is still inside its own line.

The fix is a 16-bit decrement in `RuntimeErrorHandler` (`errorhandler.asm`) — report the opcode that
failed, not the one after it. Every raise site is at least one byte into its statement (operand fetches
`iny` past the byte they read), so `-1` can never leave the failing statement, and at worst lands on
its first byte.

Verified across the error set — 16 programs compiled and run, **0 decoding to the wrong line**:
`BAD ARRAY INDEX`, `DIVIDE BY ZERO`, `OUT OF DATA`, `STRUCTURE IMBALANCE` (from both `RETURN` and
`NEXT`), `INPUT/OUTPUT ERROR`, and `OUT OF RANGE` (from both `MID$` and `SQR`). The cases that prove
`-1` cannot overshoot are the two with the fault on **line 10**, where there is no earlier line to fall
back into: a bare `RETURN` reports `$0007` against a line starting at `$0006` — one byte of margin, and
it holds. End to end afterwards: a `RETURN` alone on line 80 reports `$0037`, and GPC.ERR answers
"ON/NEAR BASIC LINE 80" (it used to answer "ON BASIC LINE 90").

### The `storage` section had silently run off the end of its 1K hole — FIXED

`common.inc` places the `storage` `.dsection` at `$0400` and the code at `$0801`. That is **1025
bytes, and no more** — the section simply carries on over the top of the BASIC stub when it runs
out, and nothing says a word. It *had* run out. `IONameBuffer` sat at `$07F1` with 64 bytes declared
and only 15 of them below `$0801`:

```text
IONameBuffer  = $07F1
"SOURCE.PRG" + ",S,R" + NUL  =  15 bytes  ->  $07F1 .. $07FF
```

It fit by **one byte**, and only because the two filenames were hardcoded and both were ten
characters. A twelve-character name would have written straight over the BASIC link pointer at
`$0801` and destroyed the running program. Nobody had ever been able to reach that, because nobody
could change the names.

`GPC.INPUT` makes the names arbitrary, so this went from latent to certain — it is what the first
`GPC.INPUT` build actually did (`?SYNTAX ERROR`: the blanking loop wiped the BASIC stub). The
compiler's buffers — `IONameBuffer`, `SourceLine`, `newWorkspacePage` and the three control lines —
are now in the **`code`** section, which lands above `ObjectBase` and is discarded when the object
code is written, so they cost a compiled program nothing. `storage` is back to `$0400..$06F0`.

There is now a `.cerror` in `common.inc` that fails the build if `storage` ever crosses `$0801`
again. **Nothing warned. That is the whole lesson** — a `.dsection` given a fixed origin will
happily overrun whatever is above it, and the failure surfaces as a corrupt program somewhere else
entirely.

### `REBOOT` was a hard reset — FIXED

`REBOOT` did the offset-2 I²C write to the SMC, which makes the SMC assert the system reset line.
That is a **hard** reset — the physical reset switch — and it is `RESET`'s job, not `REBOOT`'s.
`REBOOT` is supposed to be a *software* reset through the ROM's own reset vector, touching no
hardware at all. Tier 1 implemented one keyword's behaviour under the other's name, and because
Blitz had no `RESET` at all there was nothing to collide with and nothing to notice.

Nothing caught this, and nothing could have: on the emulator the two are indistinguishable — both
restart the machine and reprint the boot banner — and no suite or benchmark uses `REBOOT` (they all
use `POWEROFF`). It took reading the ROM's dispatch table to see it, which is the same lesson as
`BVERIFY`: **the keyword's behaviour is whatever bank 4 says it is.** Now `RESET` is the SMC write
and `REBOOT` is `stz $01` / `jmp ($FFFC)`.

### `OPEN` and `CLOSE` clobbered the interpreter's instruction pointer — FIXED

**`Y` is not a spare register. It is the live instruction pointer.** `NextCommand` fetches every
P-code byte with `lda (codePtr),y`, and `FixUpY` only folds `Y` back into `codePtr` when it crosses
`$80`. So between folds, `Y` *is* how far into the program we are. A command handler must therefore
hand `Y` back exactly as it found it (or advanced past the inline operand bytes it consumed, which
for `OPEN` and `CLOSE` is none).

`CommandXOpen` and `CommandClose` did not. Both call the KERNAL, which is free to trash `Y` — and
`SETLFS` does not merely trash it, it **takes `Y` as an argument**: `Y` is the secondary address. So
every `OPEN` resumed execution at `codePtr` + *the secondary address the user asked for*, and every
`CLOSE` at `codePtr` + whatever `CLOSE` happened to leave behind.

Whether a program survived that was pure luck of code layout, which is why the symptoms made no
sense and every pattern anyone fitted to them was a coincidence:

| what it looked like | what it actually was |
|---|---|
| long filenames fail, short ones work | different name lengths → different code offsets |
| the `"$"` directory open fails | one-character name, so a short offset that happened to land badly |
| every *second* `OPEN` fails | the float-stack bug below, a genuinely separate fault |
| `OPEN` fails after a `BSAVE` | `BSAVE`'s P-code moved the `OPEN` to a different offset |

It also explains why the runtime error it raised pointed nowhere: `RuntimeErrorHandler` reports
`codePtr + Y`, so a clobbered `Y` produces a garbage `@ $xxxx` — and that garbage address is what
sent every earlier attempt at this bug looking in the wrong place. The fix is `phy` after `.entercmd`
and `ply` before `.exitcmd`, and it is four lines.

**Every other KERNAL caller in the runtime was already correct** (audited: graphics, mouse, joy, I²C,
sound, sleep, `TI`, `ST`, `LINPUT`, `BLOAD`/`BSAVE`, and the `XPrintCharacterToChannel` /
`XGetCharacterFromChannel` interface routines all bracket the call with `phy`/`ply`). `OPEN` and
`CLOSE` were the only two, and they were also the only two that skipped the `ldx #$FF` below. The
tell for the whole class is a `jsr X16_…` inside a `;; [pcode]` handler with no `phy` above it.

### `OPEN` after any load or save — FIXED, same cause

`BSAVE "F",8,0,A,B` followed by `OPEN 1,8,2,"F,S,R"` raised an I/O error while the same `OPEN` on its
own worked perfectly. This was the `Y` bug above: `BSAVE` is more P-code, so the `OPEN` after it sat
at a different offset, and the KERNAL's leftover `Y` sent execution somewhere fatal from *there* and
somewhere harmless from where it had been tested alone. `BSAVE` was never at fault — which is exactly
what the old note here concluded, having ruled out the bank registers, the written file, and the
logical file number one by one, and then looked for the fault in `BSAVE` anyway because that is what
the reproducer named. Now `BSAVE` → `OPEN` → `CLOSE` → `OPEN` → `CLOSE` is byte-identical to stock.

### `OPEN` and `CLOSE` never emptied the float stack — FIXED

Every command in Blitz ends `ldx #$FF`, because a command consumes all of its arguments and the next
one's are pushed from slot 0. `CommandXOpen` and `CommandClose` were the only two that did not, so
OPEN left the stack pointer at 3 and CLOSE at 0.

That is not a leak, it is a corruption: **`CommandXOpen` reads its arguments from slots 0-3
ABSOLUTELY** (`NSMantissa0+0` … `+3`), which only works if the stack started empty. So the *second*
`OPEN` in any program read whatever happened to be sitting in those slots, handed the KERNAL a junk
filename pointer and a junk logical file number, and took the machine down. File I/O had only ever
worked for the first `OPEN` in a program.

### A failed I/O operation named a line at random — FIXED

Same root cause, one level down. Every error exit — `XPrintCharacterToChannel`, `XGetCharacterFromChannel`,
the I²C commands, the SMC ones, and all five of `loadsave.asm` — jumped straight to `.error_channel`
with `Y` still holding whatever the KERNAL had left in it. `RuntimeErrorHandler` reports `codePtr + Y`,
so the `@ $xxxx` on a runtime I/O error pointed at a line chosen by the KERNAL rather than the line
that failed. **That false address is what hid the `OPEN` bug**: it sent every previous investigation
looking at the wrong statement, which is why the fault kept seeming to be in whatever came *before*
the `OPEN` — `BSAVE`, usually.

`loadsave.asm` needed a small restructure to fix: `LoadSaveError` unwinds a `jsr`'s worth of stack to
reach the saved `Y`, and `BVERIFY`'s mismatch case reached it by a bare `jmp`, at a different depth.
The mismatch now goes through `sec` / `jsr LoadSaveCheckError` like every other failure, so there is
exactly one stack shape to unwind.

Verified by putting the same failing `BLOAD` at two different points in a program: `@ $0017` at the
top, `@ $003A` after five `PRINT`s — a delta of 35 bytes, which is 7 bytes of P-code per `PRINT`.
The address tracks the code now. A `BVERIFY` mismatch is still detected and a matching one still
passes silently.

### `FMPLAY` / `FMCHORD` / `PSGPLAY` / `PSGCHORD` hard-crashed — FIXED

All four string-playing audio commands go through `X16_Audio_Parameters8_String` (`audioparams.asm`),
and it set up its `JSRFAR` payload with a **`jsr`** where every other call site in the tree uses a
`.word`:

```asm
        jsr     X16_JSRFAR
        jsr     X16A_bas_playstringvoice     ; <-- assembles to 20 0c c0
        .byte   X16_AudioCodeBank
```

`JSRFAR` takes its target from the *three bytes following the `jsr`* — address, then bank. Those bytes
were `20 0c c0`, so it far-called **address `$0C20` in bank `$C0`**: the middle of the compiled
program's own code, in a bank that does not exist. On return it landed on the stray `$0A` bank byte and
executed it as `ASL A`. Confirmed by rebuilding with the bug: `FMPLAY 1,"CDEFGAB"` `BRK`s straight into
the machine-language monitor and hangs. With the `.word` it plays and the program runs on.

The suites never caught this because **nothing tests audio** — the nine suites are float, then
compiler-runtime (binary/compare/unary/parenthesis/variables/arrays). Worth remembering the next time
a runtime command "obviously works".

### Values past 2^31 — FIXED, in two halves

The mantissa holds 31 bits plus a sign (in `NSStatus`), so `2147483647` is the largest integer it can
hold *bare*. Anything larger has to become a float, mantissa x 2^exponent. Two independent things
stopped that working, and both are now fixed:

1. **The literal parser wrapped silently.** `ESTAShiftDigitIntoMantissa` (`tofloat.asm`) did
   `mantissa = mantissa*10 + digit` with no overflow check at all — `FloatShiftLeft` is a `rol` chain,
   so bits pushed out of bit 31 were simply dropped. `2196679407` compiled to `-49195759`,
   `2147483648` to `-0`. Now the quick path runs only while the result still fits and the rest goes
   through `FloatMultiply`/`FloatAdd`.

2. **`PRINT` could not show a positive exponent.** `MakePlusTwoString` (`tostring.asm`) rendered the
   **mantissa** in base 10 and never looked at `NSExponent`, so a correctly-held 3e9 printed as
   `1500000000`. Now `FloatToStringScientific` handles it in E notation, as BASIC does.

The arithmetic was **fine all along**, which is why (2) went unnoticed for so long: the values were
right, only `PRINT` lied about them.

### The float ops truncated, and truncation is biased — FIXED, re-measured 2026-07-31

**The drift below is gone.** Re-measured against stock R49 after both rounding fixes landed, every
literal in the table now prints exactly as stock does:

| literal | Blitz (was) | Blitz (now) | stock |
|---|---|---|---|
| `1E15` | `9.99999999E+14` | `1E+15` | `1E+15` |
| `1E20` | `9.99999998E+19` | `1E+20` | `1E+20` |
| `1E30` | `9.99999997E+29` | `1E+30` | `1E+30` |
| `1E38` | `9.99999996E+37` | `1E+38` | `1E+38` |

The controls (`3E+09`, `1E+10`, `2.19667941E+09`, `SQR(2)`, `1/3`, `.5`, `-.5`) still match too. What
follows is the original diagnosis, kept because it explains *why* the two rounding fixes below were
the right ones — not because any of it is still outstanding.

Of the three divergences that remained after it, one is fixed and two are left:

- **`LOG(1)` gave `3.2277181E-10` where stock gives `0` — FIXED.** `FloatLogarithm` computes
  `log(f) + k*log(2)`; at exactly 1 those are `-log(2)` and `+log(2)`, so the answer is the
  difference of two nearly equal numbers and is only as exact as the polynomial is at the very END
  of its fitted interval (`f = 0.5, k = 1`). It was not. Every other logarithm measured already
  agreed with stock, so `log.asm` special-cases the single value rather than disturbing the
  polynomial: normalised, 1.0 is the only value with mantissa `$80000000` and exponent `-31`, so
  the test is an exact identity. **Deliberately not `FloatCompare`** — that ignores the low 12 bits
  of the difference ("almost equal", ~1 part in 500,000), so it would also swallow everything just
  either side of 1 and return 0 for logarithms that are genuinely non-zero. Verified: `LOG(1)` is
  now `0`, `LOG(2)`/`LOG(10)`/`LOG(.5)`/`LOG(100)`/`LOG(1000)` still match stock exactly, and
  `LOG(1.0001)`, `LOG(.9999)`, `LOG(1.000001)` still return non-zero.

  Logs *near* 1 differ from stock in the last digits either way (`LOG(1.000001)`: stock
  `1.00043122E-06`, ours `9.9930152E-07`, true `9.99999E-07` — ours is marginally closer). That is
  inherent cancellation in `log(1+e)`, present in both implementations, and untouched by the fix.
- **`EXP(2)` gives `7.38905609`, stock `7.3890561`** (true value `7.389056099`) — one in the 9th
  significant digit, again polynomial accuracy.
- **`999999999.4` prints `999999999`, stock prints `1E+09`.** Stock's 40-bit format cannot hold the
  `.4`, rounds up to `1000000000`, and switches to E notation past 9 digits; we hold it and print the
  correctly-rounded 9 digits. Ours is the more accurate answer, so this belongs with the deliberate
  "integers below 2^31 print in full" deviation rather than with the bugs.

The original diagnosis follows. This was **not** a printer bug. `FloatMultiplyShort` and `Int32ShiftDivide` both **truncate** — they
never round to nearest — so every operation lands slightly LOW, and because the error always points
the same way it accumulates instead of cancelling. `FloatScalePower10` applies a power of ten a
tableful (10^9) at a time, so `1E38` is four chained multiplies and comes out about four ulp light.
The printer then faithfully reports the value it was given.

Measured, so it is not a guess: `b = 1E15 : PRINT b/1000000` gives exactly `999999999`, and
`PRINT b/1000000 - 999999999` gives exactly `0`. The true quotient is `999999999.574`, and the nearest
value the format can hold is `999999999.5` — so the divide lost a full ulp *below even truncation*.
Had it rounded, the printer's own rounding would have carried it to `1000000000` and printed `1E+15`.

**The fix is round-to-nearest in `FloatMultiplyShort` and `Int32ShiftDivide`** (keep the guard bit,
increment when it is set). It is a core numerical change, so it wants its own pass and its own
verification — and note the suites **cannot see it**: they assert through `f.cmp`, which is
`FloatCompare`, and that deliberately ignores the low 12 bits. Check it with the raw-float-bytes probe
instead (hand-build the stack slots in a throwaway `.asm`, `jsr` the routine, read the result bytes out
of the `-dump R` image; `bin/x16emu` dump.bin is a flat RAM image so byte offset == address).

**`Int32ShiftDivide` — DONE.** The divide now rounds to nearest. The wrinkle is the 31-bit mantissa
(normalised to bit 30, not bit 31): `Int32ShiftDivide` yields floor((a<<30)/b) as a 30- OR 31-bit
value, and rounding has to respect the `FloatNormalise` that follows. Bit-30 set → 31-bit, one guard
bit rounds it; bit-30 clear → 30-bit, so run one extra division step to make the new low bit a real
quotient bit (drop the exponent to match) then round, and renormalise a carry out of bit 31. Verified
126/126 against exact round-to-nearest with the probe; the old code failed ~half. A naive single guard
bit does **not** work — it double-counts in the bit-30-clear case and overshoots.

**`FloatMultiplyShort` — DONE.** The multiply now rounds to nearest. Measured with the probe, the old
truncating multiply was wrong in ~55% of large-product cases (56/102) and by up to ~1.9 ULP. The "up to
two ULP" looked like truncation compounding as bits fell off, but it is **not** — the shift-add loop
already keeps the top 31 bits *exactly* (proved by simulation: the kept mantissa plus every dropped bit
reconstructs the full product, so the accumulator is exact `floor(P / 2^Y)`, error strictly < 1 ULP).
The extra ULP is the **same bit-30 wrinkle as the divide.** The product of two normalised mantissas is
in `[2^60, 2^62)`, so the 31-bit result lands in `[2^30, 2^31)` (bit 30 set) *or* `[2^29, 2^30)` (bit 30
clear); in the second case `FloatNormalise` shifts it left one place afterwards, which moves the rounding
point out from under a single guard bit. So capture **two** dropped bits at both shift points (`FMulGuard`
= 0.5 ulp, `FMulGuard2` = 0.25 ulp): if bit 30 is set, round on the guard; if bit 30 is clear but bit 29
set, fold the guard in as the real low bit it now is (`dey` to match the ×2) and round on guard2; if
neither is set the value is too small to have dropped a bit, so leave the whole normalise to
`FloatNormalise`. Verified **106/106** within 0.5 ULP with the probe. A single guard bit gets 88/102 —
the 14 it misses are exactly the bit-30-clear cases, where it rounds on a bit that is about to become a
real mantissa bit. The `>>=8` fast path did not have to change: it drops bits 0–7, so bit 7 is the new
guard and bit 6 the new guard2, and the suites (incl. the fast-path-heavy compiler-runtime `binary`) stay
green.

### Cosmetic

- **`PRINT` padded a number with a space, stock pads with a cursor-right — FIXED.** After printing a
  number `PrintNumber` (`print/printvalues.asm`) emitted `$20` where stock emits `$1D` (CRSR-RIGHT).
  Both advance one column, so on screen they are indistinguishable — but they are different *bytes*,
  so a numeric `PRINT#` to a file, or a `PRINT` through `CMD`, wrote something stock would not. Now
  `PrintNumber` emits `$1D`; verified byte-for-byte against stock R49 (`[`,`$20`,`5`,`$1D`,`]` for a
  positive, `[`,`-`,`5`,`$1D`,`]` for a negative). The leading space (the sign column) was always
  correct — it comes from `FloatToString` — only the trailing pad was wrong. A terminal diff could
  not see this, because `$1D` renders as nothing; found by hexdumping `PRINT n;"X"`.
- **`PRINT` kept a leading zero — FIXED.** Blitz printed `0.5` where stock X16 BASIC prints `.5` (and
  `-0.5` where stock prints `-.5`). `FloatToString` (`utility/float/tostring.asm`) writes the integer
  part first, so a pure fraction came out with a `0` in front. It now drops that zero when it is the
  whole integer part — the character before it is the sign/space, not another digit — so `10.5` and
  `100.5` keep theirs. Verified with the raw-buffer probe against stock: `.5`, `-.5`, `.25`, `.125`,
  `10.5`, `100.5`, and a whole `0` is untouched. The trailing zeros and the rounding were already
  fixed.
- **Integers below 2^31 print in full**, where stock switches to E notation above 9 digits: we print
  `2147483647`, stock prints `2.14748365E+09`. This is deliberate — we hold it exactly, so printing it
  exactly is *more* precise, not less. Only mentioning it because it is a visible difference.

## Compiler work — what is next, ranked

Written 2026-09-09, updated 2026-09-15. **An index, not a second copy** — each item points at the
section or memory note that holds the detail, so this list cannot drift away from the work it names.
One open feature, item 2, and one open bug, item 6; items 0, 1, 3, 4 and 5 are done. Two open
unranked items follow item 6.
Everything under `## Bugs` is fixed.

**0. Fix the `GP.FN` string aliasing — DONE 2026-09-13.** See `## Bugs` above. 3 bytes of p-code on
each string `GP.FN` call; verified in the emulator and by the quick tier.

**1. Banked `GP.ASM` — DONE 2026-09-14.** A `GP.ASM` block inside a `GP.BANKED` region is
assembled into the region's bank and runs from it, with no runtime bytes (`gpasm.asm`,
`gpasmcode.asm`). `GP.ASM LOW` keeps a block in low memory, for a blob that drives the bank register
itself; `FILEDIR`'s two are `GP.ASM LOW`. `LOW` needs `#SYMFILE`, and without one the compile stops
with `GP.ASM LOW NEEDS #SYMFILE`. A banked block with a direct store to `$00` stops with
`BANKED GP.ASM WRITES $00, USE GP.ASM LOW`; an indexed or indirect store, or a `JSR` that writes it,
is not seen. The runtime SYS handler costed on 2026-09-08 was not needed. Manual: `GP-BASIC.md`
§3.9, "In a `GP.BANKED` region".

**2. Selective handler inclusion.** The largest lever on program size and the largest job. The runtime
is **10,956 bytes copied verbatim into every program**, so `10 PRINT"HI"` ships the sprite engine, the
disk loader and the transcendental library. The compiler already knows which tokens a program's p-code
uses, so it has everything it needs to emit only the handlers referenced — see
`## Shrinking the runtime` below, which has the measurements, the `.def`-file mechanism and the
open question of an explicit switch versus inference.

**3. Dead-code elimination, as a compiler option — DONE, built in V1.1.** `GPC.INPUT` line 5 names
the removed-line file; the banner then prints `DEAD CODE: N LINES REMOVED, B BYTES SAVED` on a line
of its own. Tests DC1–DC12 run in both tiers of `source/unit-tests/gpctest.py`. The GPBMODS
measurement: `docs/memory/basl-dead-code-elimination-measured.md`.
How Prog8 does it, and where the pass can live in GPC: `docs/blitz/DEAD-CODE-ELIMINATION.RESEARCH.md`.
The handoff plan for the generic compiler option, rules and keep markers included:
`docs/blitz/DEAD-CODE-ELIMINATION.PLAN.md`.

**4. Let the compiler emit the bank switch, and delete the two-file split — steps 1 to 4 DONE
2026-09-14.** A `GOSUB`, `GP.SUB`, `GP.FN` or `FN` into a `GP.BANKED` region from
outside it compiles to `.bgosub` (`$F5`), which selects the region's bank, and `RETURN` puts the
caller's back. Step 1 is the runtime handler, `bankgosub.asm` in the GP block. Step 2 is the
compiler: `GPBankScanLines`, `GPBankLineCall` and `GPBankAddressCall` in `gpbank.asm`, tested with
the programs in `source/scratch/bgosub/`. Step 3 merged the library: the `X.BANK.INC.BL` twins and the
`SHIM.*BANK.INC.BL` files are deleted from both library copies, each program `#DEFINE`s its own bank
numbers, and `GPC-BASIC/BANKED-OR-NOT.md` and the help say how to bank a module.

How the three questions were settled:

1. **The return bank** rides on a frame of its own, `FRAME_BGOSUB` (`$E5`). It differs from the
   `GOSUB` frame in bit 0 alone, so `RETURN` restores the bank and `NEXT` does not see the change.
2. **Indirect targets are refused.** `ON n GOSUB` into a region, out of one to low memory, or
   between two regions stops with `ON GOSUB IN OR OUT OF GP.BANKED`: an `ON` entry is 3 bytes and a
   `.bgosub` is 4. Any `GOTO` into a region from outside it, from
   low memory or from another region, is refused with `NOT IMPLEMENTED`, because a `GOTO` selects
   no bank. `IF .. GOTO`,
   `IF .. THEN <line>` and `ON .. GOTO` are refused the same way.
3. **Runtime bytes:** the embedded core grew 12 B and has **4 B** left before `GPBase` moves off
   `$3700` (`docs/memory/gpc-core-page-cushion-below-gpbase.md`). SHARED has 542 B of core free.

**Step 4, 2026-09-14:** GPBMODS builds with an 11,619 B resident object (was 12,885), and GUIFRMT
with 3,538 B (was 4,098). `gpctest.py`'s inputs for both are now the merged sources, their references
are rebuilt, and `gpctest.py full` passes in 147 s: GPBMODS is CODE 41,984 FREE 9,728 with 202 dead
lines (1,413 B), GUIFRMT CODE 12,748 FREE 18,176 with 129 (1,275 B), and both stripped identities
hold. `BS.B.NUMS` and `GP-BASIC.md` §4.20 are remeasured. `banktest3.py` runs on `source/scratch/banktest3`
and passes, BANKY included. **GOTO settled, 2026-09-14:** a `GOTO` into a region from outside it
is refused in pass one by `GPBankGotoGuard`, from line numbers. It costs no runtime bytes, and
`GPC.BIN` is 29,252 B. Falling into a region from the line above it, and `RESTORE` to a `DATA` line
inside one, are not caught. **Call out, 2026-09-14:** a call out of a region to low memory is a
`.bgosub` with the region's own bank, so a low-memory routine that changes the bank no longer breaks
its caller. The record is `docs/memory/compiler-emitted-bank-switch.md`.

**5. Pass one has to say something — DONE, closed 2026-09-13.** Added 2026-09-11. The record of why
follows. The compiler printed its banner, the input and
output names, and then nothing at all until pass two started writing the object. On GPBMODS that is
**about four and a half minutes of silence** on an emulated 8 MHz 65C02, and the silence is
indistinguishable from a hang: on 11th Sep 2026 a build that was working normally was killed by a
420 s cap, and the only evidence of how far it had got was the modification time of the overlay files.
Pass two is not much better — it writes the object through CHROUT, so with `-echo` the log fills with
the object's own bytes rather than with progress.

What is wanted is a line per source line, or per hundred source lines, with the line number — the same
thing the old single-pass engine gave, which is what made a stall visible. It also gives
`compile_shared.py` something to watch other than the object file, whose growth was already retired as
a stop condition because pass two writes in bursts. Cheap, and it turns every future stall into a
number instead of a guess.

**6. `VAL` does not read an exponent sign written as text — OPEN, found 2026-09-15.** `STR$` writes
the exponent with an ASCII sign, `1E+10` and `1E-07`
(`source/ifloat32/source/utility/float/tostring.asm:489-497`). `VAL` hands the string's bytes to
`FloatEncode` unchanged (`source/runtime/source/functions/strings/val.asm:77-79`). `FloatEncode`
takes only the tokens `$AA` and `$AB` as the sign after `E`
(`source/ifloat32/source/utility/float/tofloat.asm:92-95` and `316-318`), because `ParseConstant`
feeds it tokenised source. An ASCII sign ends the number at the `E`, so `VAL(STR$(1E10))` and
`VAL("1E-07")` are both 1. Stock BASIC reads both. `INPUT` and `READ` call the same routine
(`input.asm:28`, `read.asm:27`); whether `DATA` text reaches `READ` tokenised is not checked.

Traced in source, not run. The probe, compiled SHARED:
`PRINT VAL("1E+10"), VAL(STR$(1E10)), VAL("1E-07") : END`.

The fix: compare ASCII `+` and `-` beside the two tokens in both places. `_ENExponentSign`
(`tofloat.asm:108-114`) already refuses a sign outside the exponent-sign state, so `VAL("5-3")` stays
5. Tokenised source carries no ASCII sign, so compiled constants do not change. Agree the assembly
before writing it. `KV.PUTNUM` and `KV.GETNUM` are stubs until this is done
(`docs/blitz/KV-STORE.PLAN.md` §3).

**Unranked, all under `## Wanted`:**

- **End-of-compile report: lines compiled, banks used per bank — DONE 2026-09-14.** One item a
  line, with `LOW CODE`, `LOW FREE` and a line per bank.
  `### The end-of-compile report wants more than three numbers`.
- **Show removed lines as source file and line.** Not started. The bullet under the same heading.
  Method, self-check and prototype: section 5 of `source/application/COMPILER-STATUS.md`.
- **`BASLOAD-GPC` end-of-run report in the same shape.** BEFORE RELEASE. The compiler's report it
  follows is settled. `### BASLOAD-GPC wants the same report`.
- **The report never says how much of the 4,096-byte variable arena is gone.** Not started, and the
  cheapest of these. The figure is already in `pass1VarSpace` when the report prints.
  `### The report never says how much of the variable arena is gone`.
- **A forward `FN` reference raises `BAD VALUE` -- research only, raised 2026-10-04.** `FNCompile`
  in `evaluate/term/functions.asm` looks the function up with `FindVariable`. A call above its
  `DEF FN` is not found yet and raises `BAD VALUE`, which names nothing. X16 BASIC only needs the
  `DEF FN` to have run before the call, wherever it sits in the text. The research is how to fix
  it, and whether that is worth doing at all. At the least, the error could name the cause.

**Done 2026-09-13, outside the ranking:** compiler tests in two tiers
(`docs/blitz/COMPILER-TESTS.PLAN.md`); `GP.ASM` `{VAR}` lookup reads the symbol file once a compile,
GPBMODS 317 s to 19.8 s (`docs/memory/gpasm-var-lookup-rescans-symfile.md`).

**Done 2026-09-14, outside the ranking:** the help knows about dead-code elimination, in e9d11cf.
`### The help does not know about dead-code elimination`.


## Performance

`02_floatmath` is **1.73×** (was 1.25× — see `bench/RESULTS.md`), and no longer the outlier. What is
left is fixed overhead rather than an algorithmic hole: `FloatMultiply` and `FloatAdd` normalise **both**
operands on every call, and for an integer operand that is work the new byte-skip immediately undoes.
Diminishing returns; only worth revisiting if float-heavy code matters more than features.

## Shrinking the runtime

The runtime is copied **verbatim** into every compiled program — one pre-linked image — and there is
no per-program dead-code elimination: `10 PRINT"HI"` ships the sprite engine, the disk loader and the
transcendental library it never calls.

**Re-anchored 1st September 2026.** The figures below were measured when `ObjectBase` was `$3300` and
the GP block did not exist; the argument is unchanged but every number had drifted. Current:

| | |
|---|---:|
| core runtime, `$0801`–`GPBase $3700` | **12,031** (`RT` of a GP OUT program) |
| GP block, `$3700`–`ObjectBase $3b00` | **1,024** (1,010 used, 14 free) |
| whole image, GP IN | **13,055** |

The original breakdown, at 10,956 bytes total: `runtime.library` 7,288 (the VM plus all 158 command
handlers), `ifloat32` 2,349, `polynomials` 860, `common` 415, the BASIC stub 44. The core has grown
about 1,075 bytes since — proportions, not the split, are what to reason from.

For scale: the vintage **C64 Blitz!** runtime is roughly **half** ours — its compiled `C/DIR` is
6,244 B against our own 10,992 B build of the same program (0.57× whole-program), and subtracting the
compiler's runtime-less `Z/DIR` intermediate (444 B) *estimates* the embedded runtime at ~5.8K — a
rough difference, not an exact extraction. It stays small two ways, both where our extra bytes went:
it calls the C64 ROM for floating point and number↔string conversion (verified — the compiled `C/DIR`
makes the ROM/KERNAL float calls, the runtime-less `Z/DIR` makes none), and C64 BASIC V2 has no
graphics/sprite/sound keywords to compile at all. We spend ~3.2K on our own 32-bit float (by design,
over the ROM's 40-bit) and ~2K on X16 hardware handlers. Two ways to give a program back the bytes it
does not use, neither small, plus a cheap first step that both depend on.

### Runtime without graphics — selective handler inclusion

A pure text/math program never calls `PSET`/`LINE`/`RECT`/`FRAME`/`OVAL`/`RING`/`CHAR`
(`graphics.asm`, **280 B**), and usually not `SPRITE`/`MOVSPR` (**463 B**), `TILE`/`TDATA`/`TATTR`
(**244 B**), `MOUSE` (**107 B**), the FM/PSG sound handlers (**328 B**), nor `I2CPOKE`/`VPOKE`/`BLOAD`
— ~**2 KB** of hardware handlers in all. Every one is reachable **only** through its keyword's
`VectorTable` slot, and the emitted p-code addresses commands by *token*, never by handler address —
so the compiler already has everything it needs to ship only the handlers a program references.

The obstacle is layout, not information. The runtime is one image copied whole, and these handlers sit
in the **middle** of it, so dropping one means either repointing its dead vector slot at a stub (which
reclaims nothing — the bytes stay) or a per-program relocating link (which reclaims them but is a real
linker). The honest first cut is to **group the optional hardware handlers at the tail** of the image,
in dependency order, so an unused group truncates with `ObjectBase` lowered to match — no relocator.

### A TEXT-MODE-ONLY compile option

Requested 08/09/26. The section above is the analysis; this is the switch the user wants out of it —
a compile option that says *this program is text and math only*, and drops the graphics, sprite, tile
and mouse handlers from the image it ships. On the numbers above that is `graphics.asm` 280 B,
`SPRITE`/`MOVSPR` 463 B, `TILE`/`TDATA`/`TATTR` 244 B and `MOUSE` 107 B — a little over **1 KB**, and
close to 2 KB if the sound handlers go with it.

Two things to settle before building it:

- **Explicit switch or inferred?** The compiler already knows which tokens the p-code uses, so it
  could decide by itself and never ask. An explicit option is worth having anyway as the thing that
  makes the choice visible in the end-of-compile report, and as an assertion — compiling text-only
  and then using `SPRITE` should be an error, not a silent re-inclusion.
- **What happens to a dropped keyword.** Its `VectorTable` slot has to point somewhere. A stub that
  raises a runtime error is the honest answer, but it only ever fires if the p-code scan was wrong.

It wants the tail-grouping from the section above first: the handlers sit in the middle of the image
today, so dropping one reclaims nothing until they are grouped at the end and the image truncates with
`ObjectBase` lowered to match.

### Runtime on X16 ROM floats

`ifloat32` + `polynomials` are **3,209 B — 29 % of the runtime** — of custom 32-bit float and
transcendentals. The X16 has a complete 40-bit floating-point BASIC in ROM (bank 4, which a compiled
program is already running under), so calling it — the way C64 Blitz calls the C64 ROM — would drop
most of that and move the runtime toward the C64 figure. But the saving is **gross, not net**: the
marshalling glue below is added back, and it is not a drop-in — which is the whole reason to weigh it
against the cost:

- the number format changes (31-bit mantissa + separate status/exponent → 40-bit FAC), so **numeric
  results change** and the suites move with them — `f.cmp` tolerance would have to be re-baselined;
- every operand marshals through FAC1/FAC2 instead of the custom **12-deep zero-page number stack**,
  and that stack currently lives in the same zero page the ROM's FAC scratch wants;
- the integer fast-paths the 32-bit format buys (`FloatInt8Multiply`, integer add/compare) go away —
  which is exactly the speed the fork spent those 3.2K to get.

It is the single biggest lever and the single biggest rewrite. Parked as the deliberate
size-for-speed trade to revisit only if footprint ever outweighs it.

### The cheap first step both of the above want

`polynomials` (860 B, the transcendentals) and the string→float parser inside `ifloat32` (~518 B,
reached at runtime **only** by `VAL`) already sit at the very **tail** of the runtime image
(`$2f71`…`$3300` is entirely `FloatSine`/`Cosine`/`Exponent`/`Logarithm`/… and their coefficient
tables). A program that uses no `SIN`/`COS`/`^`/`SQR`/… and no `VAL` could therefore ship a runtime
**truncated** below them, `ObjectBase` lowered to match — no relocation, the handlers below keep their
addresses, the dropped vector slots just never execute. It needs the compiler to scan the emitted
p-code for those opcodes and pick the trimmed image, and the generated `vectors.asm`/`links.asm`/
`pi.asm` made conditional (repoint the dropped slots to a range-error stub, inline `PI`'s constant).
Bounded work, ~**1.4 KB** off a non-trig/non-`VAL` program, and it builds the conditional-runtime
machinery the two larger items above both need.

### DONE 01/09/26 — `GP.SELECT`'s frame is dead weight for a variable selector

Noted 30th August 2026 while costing a block `GP.IF`; nothing here is urgent, it is the first move if
opcode or GPB pressure ever does bite.

`GP.SELECT` costs **127 B** — 112 of code (`gp.select` 44, `gp.case` 42, `gp.else` 4, `gp.endsel` 10,
`SelectFindFrame` 12) plus 12 of vector slots. **98 of those 127** (`gp.select` + `gp.case` + the
finder) exist for one property: the selector is evaluated **once**, into `FRAME_SELECT`, because
`new.line` resets the number stack at every source line and a value left there would be gone by the
first `GP.CASE`.

**Every `GP.SELECT` in the tree selects on a plain variable**, so not one of them needs it:
`BMX.DEPTH` ([BMX.INC.BL:401](../GPC-BASIC/BMX.INC.BL)), `LINEINPUT.CODE`, `MENUVERT.CODE`,
`LINEINPUT.KEY` (`FORM.EXP.BL`), `KEY.CHAR` and `CLASSIFY.N` (`SELECT.EXP.BL`). Re-reading a variable
per alternative gives the identical result and is, if anything, cheaper than `gp.case`'s six-byte
frame copy plus `SelectFindFrame`.

**THAT VERDICT IS REVERSED AS OF 1st SEPTEMBER 2026, and only because the boundary moved.** It was:
*deleting the keyword frees no program bytes, which is why it stays* — 1,970 B used of a page-aligned
2,048, so 1,970 − 98 = 1,872, still above the 1,792 that would give a page back. Bytes inside the
block are headroom, not program size, until they cross a page.

The block is **1,108 B used of a page-aligned 1,280** now, after the stash, the sort and the in-place
string statements left it. **1,108 − 98 = 1,010, which is under 1,024** — so removing the general path
drops `ObjectBase` `$3c00` → `$3b00` and hands back **512 bytes to every GP program**, object and
workspace floor both.

Nothing about the code changed; check which side of a page a change lands on before costing it, because
that is the whole answer. (The 12 B of vector slots are still in the core, which carries ~40 B of
padding below `GPBase`, and still move nothing.)

**SHIPPED 1st September 2026, as option 2 below.** The selector is a plain numeric scalar
(`compiler/commands/select.asm` refuses an expression or an array element and says why), all four
keywords are markers aliased to `CommandXIfMark` in the core, `gp-runtime/commands/select.asm` is
deleted, and only `GP.DO` opens a stack frame any more — `.unwind` and the FixBranches depth walks
count loops alone. `ObjectBase` `$3c00` → `$3b00`, image 13,311 → 13,055, and a program whose only
GP keyword is a select is now **GP-BASIC OUT** at `RT 12031`, exactly as `GP.IF` already was.
Verified: SELR/SELP/SELQ/SELS/SELBUG/SELN probes, `UNWIND.EXP.BL` (its three selectors now assign
to `UT.SEL` first), `SORT.EXP.BL` 8/8, `STRCTST` 20/20, `ISO.EXP.BL`.

**The first attempt was reverted on FALSE evidence, and the day went to finding that out.** The
headless harness's `readable()` filter kept only printable runs of 4+ characters — built to keep
object bytes out of a compile log, applied to RUN output — so every probe that printed a 2-character
verdict (`B1`, `A0`…) looked like it printed nothing, in exactly the programs whose long-printing
twins passed. The “miscompile” chased for hours did not exist; the p-code dump that proved every
branch correct was what finally pointed back at the harness. Rule: when output LOOKS missing, read
the raw log before reading the compiler.

`GP.DO`'s frame is not the same case and is not a candidate: it holds the loop counter and the return
position, which a counted loop genuinely needs. Only `GP.SELECT`'s is dead weight, and only when the
selector is a plain variable.

Two steps, and they buy different things:

1. **A compile-time fast path.** When the selector parses as a plain numeric variable, emit the
   variable reference directly at each alternative instead of `gp.select`/`gp.case`, and skip the
   frame entirely. Compiler-side, so free against the runtime budget, and it keeps
   `GP.SELECT RND(1)*3` correct on the general path. **This buys speed, not bytes** — both paths
   still have to exist. (Watch the p-code: a variable reference is ~3 B against `gp.case`'s 1, so a
   long alternative list may come out slightly *larger*. Measure before believing it is free.)
2. **Restricting the selector to a variable** — the general path deleted, a volatile selector spelled
   `T = RND(1)*3 : GP.SELECT T` by hand. Only then do the **98 B** and **2 sub-256 opcodes** actually
   come back, and even then as GPB headroom (78 → 176 B) rather than program size.

Related: the same survey found `GP.SELECT` and an `GP.IF`/`GP.ELSEIF` chain within ~3 bytes of each
other on LINEINPUT's real seven-way dispatch (~75 B against ~78 B), so the two constructs are a
readability choice, not a size one.

## `BMX.INC.BL` wants the `GP.ASM` treatment

**The BMX loader is the last big BASL routine still doing per-byte work in BASIC**, and it is the
one place left where that is measurable to a user: a bitmap is 320×240 at 8bpp, so the paint loop is
counted in tens of thousands of iterations rather than the hundreds a menu or a dialog costs.
Everything else that mattered has already moved — `GPC-BASIC-TOOLS-SRC/editor`'s two renderers went to `GP.ASM`
and came back **123× and 109×** faster, and the p-code got *smaller* because the `FOR` loops removed
were bigger than the assembly that replaced them.

The shape is known and is the same one `STASH.INC.BL` and `SORT.INC.BL` use: BASIC works out the
address of a row or a run and the assembly moves the bytes. BMX is a better fit than either, because
the destination is VERA's auto-incrementing data port — a fixed address — so the inner loop is a
`LDA`/`STA` pair with no pointer arithmetic in it at all, and the `FX` 32-bit cache write the editor
uses to flush four bytes per store applies directly.

Not started. Worth measuring `BMXSPD.EXP.BL` before and after, since that sample exists precisely to
say how long a paint really takes.

## GP.ASM `{VAR}` under BASLOAD — DONE, by reading `#SYMFILE`

`{VAR}` reaches a BASIC variable from inside a `GP.ASM` block, and it now does so under BASLOAD,
which is the workflow everything in `GPC-BASIC/` uses.

**The problem was that BASLOAD renames variables and does not rename REM text with them.** It
crunches `N%` to `A%` in the code — that is how it offers 64 significant characters on a two
character BASIC — while the REM carrying `LDA {N%}` is stored byte for byte, which is the very
property that lets an assembly body survive tokenisation at all. The two halves of the feature
wanted opposite things from the same tool.

**`#SYMFILE` is BASLOAD's own record of the mapping, and the compiler reads it.** The source says

```
#SYMFILE "@:PROG.SYM"
```

at the top, named to match the PRG — compiling `PROG.PRG` reads `PROG.SYM`, the convention
`source/gpc/build_basl.py` already followed. Nothing in the syntax changed: `{N%}` is still written
the way the variable was written.

- `BLC_SYMLOOKUP` (api.inc) is the seventh compiler-to-application call.
  `source/application/source/compiler/symfile.asm` does the scanning, because the file name is
  derived from `GPC.INPUT`'s source line and that is an application symbol — the same reason
  `ScanGPUsage` lives there. The two buffers are the compiler's, which the application can see
  because it links the compiler library; the other direction is what breaks the standalone build.
- **The symbol file carries the sigil** — `PR$` is filed as `PR$`, and an array as `PR$(`. The
  `{VAR}` lookup appends the sigil of the name it was given before it searches.
- **The LABELS section is skipped.** Its lines have the same shape but its values are BASIC line
  numbers, so a label could otherwise answer for a variable of the same name.
- **A missing symbol file is detected by the banner, not by the open.** CMDR-DOS opens a file that
  is not there quite happily and only reports it on the first read, so a missing file arrived
  looking exactly like an empty one and was reported as "the name is not in it". Every symbol file
  starts `BASLOAD n.n.n SYMBOL FILE`; that is what is checked.
- Both errors are compiler-only text, in compiler space rather than the shared error table — that
  table is in `common.library`, below `GPBase`, and is copied into every compiled program, so a
  message there would cost every program bytes for a diagnostic only the compiler can print.

Verified on R49 three ways: a BASL program whose `COUNTER%`/`RESULT%` BASLOAD crunched to `A`/`A0`
compiles and prints `COUNTER= 65 / RESULT = 66`; deleting the symbol file gives
`NO SYMBOL FILE FOR {} @ 5` and no object; and a `{VAR}` naming a variable BASIC never used gives
`UNKNOWN VARIABLE IN {} @ 3` and no object.

## Growing the object buffer — DONE, by moving the runtime out of RAM

**12,800 -> 23,296 bytes.** `FreeMemory` `$6D00` -> `$4400`. The compiler is no longer what limits
program size in any mode: every run-side ceiling (18,432 embedded GP-BASIC OUT, 17,664 shared GP-BASIC OUT,
16,384 embedded GP-BASIC IN, 15,616 shared GP-BASIC IN) is now below the buffer, where all four used to be
above it.

> **The four ceilings above have drifted and the buffer figure with them.** `FreeMemory` is `$4800`
> now, so the buffer is 22,272; and embedded GP-BASIC IN measures **17,408**, not 16,384 -- confirmed
> by a build landing on `OK CODE 17406 FREE 4096`, `FREE` being exactly `MIN_WS_PAGES`. The
> conclusion of this section is unaffected (the buffer is still above every run-side ceiling, which
> is the point), but quote the measured numbers in "THE REAL MAXIMUM PROGRAM SIZE" below, not these.

**The fix was not the banked-RAM plan this section used to describe.** That plan wanted 22 pages of
*compiler* moved to `$A000-$BFFF`, and its own conclusion was that the bytes are in code, and code
in banks is a whole-compiler audit. The measurement that killed it also replaced it: of the 14,079
bytes of runtime sitting in low RAM through every compile, the compiler *calls* nothing at all in
`runtime.library`, `polynomials.library` or `gp.library` — 10,892 bytes — and referenced them in
exactly **two instructions**, both `gpscan.asm` reading `VectorTable`. The runtime was in RAM only
so that `WriteObjectCode` could copy it into the output file.

So it is a file now. `GPC.IMG.nnn.BIN`, linked at `$0801` by its own pass over the same libraries in
the same order, streamed into `OBJECT.PRG` a page at a time at write time. What changed:

- **Two links** (`source/application/Makefile`). Link one is the image; link two is the compiler,
  taking only `common.library` and `ifloat32.library` — the subset
  `source/unit-tests/compiler-runtime` has linked for years.
- **`genrtimage.py`** is the only thing that crosses between them: `GPBase`, `ObjectBase`, the two
  patch offsets, and `GPUsageBits`.
- **`ScanGPUsage` reads a 32-byte bitmap** instead of the runtime's 386-byte vector tables. It never
  wanted the handler address, only "is it above `GPBase`", which is one bit — computed at build time
  against the image's own linked table, so the question is still asked by address and still follows a
  handler that moves into or out of `gp-runtime/`.
- **`PatchOutCompile` and the in-memory "RUN a second time" path are gone.** They cannot work without
  a resident runtime. That path was a dev convenience with a size ceiling of its own and was already
  parked here as a cleanup; it is now deleted rather than fixed.
- **The image is build-numbered** from the same `rtbuild.txt` stamp as the shared runtime, for the
  same reason: under a fixed name a stale image is still *found*, and produces a program that loads
  and then misbehaves. Numbered, a stale one is absent and the compile stops with `NO RUNTIME IMAGE`
  before `OBJECT.PRG` is created.
- **`10object.divider` fills its own alignment.** A bare `.align 256` emitted nothing once the
  compiler stopped following it — 64tass writes alignment fill only to place the bytes after it — so
  the image came out 78 bytes short and every byte of p-code would have landed at the wrong address.

**Verified**, not just built: the runtime half of a compiled `OBJECT.PRG` is byte-identical to the
image for all 12,031 bytes of the GP-BASIC OUT cut, with the only differences the two patched immediates
(`$00` -> `$37` code page, `$00` -> `$48` workspace), and the object runs.

## Wanted

### `FILEPICK` wants MSEDIT's picker features — DONE 2026-10-03

`PICKFILE` in `FILEPICK.INC.BL` does what MSEDIT's picker does: `..` and the directories, the
folders toggle on F, delete on D, dot-files left out, MSEDIT's keys and MSEDIT's box. Blocks and
type are shown. TURBO GPC's Open picks its file with it. Step 5 of The GUI in the editor in
`docs/blitz/TURBO-GPC.PLAN.md` has the full behaviour.

Still open:

- **Capacity.** MSEDIT's picker holds 157 entries. TURBO's list space, `TURBO.PICK.BYTES`, is 6,144
  bytes in bank 14 and holds 95.
- **The overwrite question.** Save As is an input box and does not ask before it overwrites a
  file. MSEDIT asks `Overwrite existing file? Y/N` when the name exists.

The spec is `dos_tools/x16-MSEDIT`.

### The library's remaining floats to `%` — OPEN, before release, raised 2026-10-03

The TURBO GPC GUI change converts the 14 modules it touches, public names included: `BANKMGR`,
`STASHVRAM`, `THEME`, `MENU.INC.BANKED`, `MENU`, `MENUPULL`, `GUI`, `COMBO`, `CHECK`,
`GUI-DIALOGS`, `FILEIO`, `FILEDIR`, `FILEPICK` and `KVBIN`. It fixes their callers in the same
pass. `docs/blitz/TURBO-GPC.PLAN.md` has the plan, under "The GUI in the editor".

Every other library module is converted before the release. The projects that use them follow:
GPBMODS, XBASE, GPB.HELP and GUIFRMT. `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/INT16-HANDOFF.md` has
the rules and the hazards. Run `source/gpc/int16scan.py --check` after each module. A missed caller
compiles clean and writes a different variable.

A `%` saves 4 bytes a scalar and 4 bytes an array element. An address and a `FOR` index stay float.

### A debugger in TURBO GPC — RESEARCH, raised 2026-10-04

Work out how TURBO GPC can run the program it is editing under a debugger: breakpoints, step,
continue, a look at variables, and a return to the editor at the source line.

What exists to build on:

- The compiler's map file has one row per line: the line number and its object address.
- BASLOAD's `#SYMFILE` (`NAME.SRC.SYM`) gives the source name of every crunched label and variable.
- The runtime polls STOP through the vector at `$0328` every 16 p-code words.
- A runtime error in a region prints `$bb:AAAA`.

Questions to answer:

1. **Breakpoints.** Is a breakpoint a trap opcode patched in at the map address, or a check on the
   p-code address from the `$0328` hook? The opcode space is nearly full, and the hook sees every
   16th word, not every line.
2. **Where the debugger lives.** A LOAD chain clears memory, so neither the editor nor its text
   survives a run. Does the debugger go in a bank, in a debug build of the runtime, or both?
3. **Source lines.** The map numbers the tokenised lines. Find what maps a tokenised line back to a
   line of the `.BASL` the editor holds.
4. **Variables.** Find where the compiler places each variable, and whether the map or the SYM file
   can give the debugger that address.
5. **The way back.** How the program returns control to the editor at a stop, with the editor's
   document intact.

### Smart editing popups in TURBO GPC — OPEN, raised 2026-10-04

A separate scan of the source builds a list of every line label and every `GP.DEFPROC` target. The
editor pops the list up at the cursor, and a pick inserts the name. The scan follows `#INCLUDE`s, so
the library's verbs are in the list.

To decide: whether the scan runs in the editor or as its own tool, where the list is kept, which key
opens the popup, and whether typing filters it.

### A standard syntax comment on every callable routine — OPEN, raised 2026-10-04

Every routine and `GP.DEFPROC` verb has a comment in a fixed form that gives its call syntax and
its parameters, one parameter a line:

    ## - FORM.ITEMS, Bank#, Address
    ## - Bank# is the bank
    ## - Address is the location in the bank

The editor shows the comment for the name at the cursor, and the popups above show it beside each
name. The scan collects it with the names.

To decide: the exact marker the scan looks for, and a sweep of the library's contract comments into
the form.

### A plain editor spun off TURBO GPC — OPEN, raised 2026-10-04

A generic text editor released on its own, built from TURBO GPC's modules with no syntax colouring,
no Build menu and no relay. It lives in its own folder with an embedded runtime. The tag
`editor-base` marks the tree it starts from.

Name candidates: TURBOPAD, GPEDIT, EDIT16, NOTE16, PAD16. Taken: X16EDIT (Stefan Jakobsson).

One source, two programs. Every `TG-*.BASL` module is shared. The colouring moves out of
`TG-VIEW.BASL` into its own module, and the plain editor includes a stand-in that draws plain rows.
`TURBO.BASL` and the plain editor's main file each pick their modules.

Shared work comes first, the split after it:

1. Themes: colour sets, chosen in the editor.
2. Saved settings: theme, tab width, last file, find history.
3. Tabs: shown at a set width, inserted as a tab or spaces.
4. Line endings: CR, LF or CRLF kept as the file had it, chosen on Save As.
5. Encoding: PETSCII or ASCII on load and save.
6. Save As, and a prompt for unsaved changes on Quit and Open.
7. A file named at launch opens.
8. An About box and a key help screen.
9. Long lines: the length limit and the sideways scroll.

The plain editor's own work: the release folder, a readme that fits 78 columns.

### `FILEDIR` reads a directory too slowly — QUEUED, raised 2026-09-20

A `FILEPICK` box takes about two seconds to appear, and most of that is `FILEDIR` pulling the
listing in. The pause was put down to HOSTFS. **That is wrong**: XFMGR reads the same host
directory on the same machine much faster, so the cost is in our read loop.

Where to start:

- `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GPC-BASIC/FILEDIR.INC.BL` — the loop behind `FILE.DIR.OPEN` and
  `FILE.DIR.NEXT`, which `FILEPICK.SCAN` drives once a file.
- A per-byte read is the first suspect. The precedent is measured: the editor's loader found
  `LINPUT#` **10.5x** faster than a `GET#` byte loop, and `BINPUT#` is itself a `CHRIN` loop capped
  at 255 bytes.
- `MACPTR` wraps banks itself, and the note saying its caller is `STASH` rather than `FILEDIR` is
  worth re-testing against a measured number.
- Time it before touching it.

### A label's address as a value, and a `GOSUB` through it — RESEARCH, raised 2026-09-19

A program cannot take a label's address and call it at run time. The wanted shape is a callback:
store `MY.MENU.CODE.LABEL`'s address in a variable, then `GOSUB` through the variable. Nothing
built.

Why nothing present does it:

- BASLOAD turns the label into a line number, and the compiler turns that into a fixed p-code
  target. No keyword returns the target as a value, and no `GOSUB` takes one from a variable.
- `GP.CALL` does a JSR to machine code. A label's body is p-code, so calling its address runs p-code
  as 6502 and crashes. It also pushes no GOSUB frame, so the label's `RETURN` has nothing to return
  to.
- In a `GP.BANKED` region the target needs its bank as well as its address.

What works now is a handler number: `ON N GOSUB A, B, C` for a dense `1..n`, `GP.SELECT` for a
sparse one. `ON ... GOSUB` makes no banked call, so a region caller or target needs `GP.SELECT`.

A build would need:

- an expression that yields a label's p-code address, and its bank when the label is in a region;
- a computed-`GOSUB` opcode that pushes the frame and jumps to the address, as `.bgosub` does when a
  bank is given. This opcode costs runtime bytes in every program.
- dead-code elimination to treat a label whose address is taken as reached.

To settle first: the syntax, how the value holds a bank, and whether the opcode fits the 52-byte
embedded cushion.

### Dynamic arrays in a bank — `REDIM`, `UBOUND`, `ERASE` — RESEARCH, raised 2026-09-17

VBA-shaped arrays whose elements live in RAM banks rather than in the workspace, so a program can
hold more data than low memory has room for. Nothing built. This is where the reading got to.

#### What is already in place

- `ArrayConvert` / `ArrayConvert1` (`source/runtime/source/memory/array.asm`) turn a subscript into
  a 16-bit offset and push it; the dereference is a separate opcode. So the index walk and the read
  are already split, which is where a bank switch would go.
- Array indirection opcodes pack as `$78 | type | write*4`
  (`source/compiler/source/variables/readwrite.asm:106`). `$7B` and `$7F` are free — the
  both-bits-set slots, the same accident the byte-type study found.
- The array header is three bytes: count low, count high, type. Type is bits 5-6 and bit 7 is the
  sublevel flag, so **bits 0-4 of that byte are unused** and can carry "this array is banked".
- `BankEnter` / `BankedExit` (`source/runtime/source/main/00runtime.asm:105`) already save and
  restore `SelectRAMBank` around a handler, for about 14 cycles.
- Handler bodies go in bank 1 free of charge. The core pays 2 bytes of `VectorTable` per opcode
  against 52 bytes of embedded cushion.
- `BANKMGR` has `ALLOC`, `RELEASE` and `COUNT`. It has no contiguous-run allocator.

#### Route A — a library module with its own assembly

Estimate 600-1,000 bytes of p-code plus 150-250 bytes of blobs. The yardstick is `STASH`, which
would be 329 bytes as a keyword.

Per element, against the measured numbers in `bench/RESULTS.md` and
`docs/memory/strcase-call-overhead-measured.md`:

| operation | cycles |
| --- | ---: |
| native array read, over a scalar read | 651 |
| bare `GP.ASM` block (`.word` + `sys` + `RTS`) | 369 |
| one keyword statement, upper bound | 533 |
| a `STRCASE`-shaped module call | 2,570 |

A `GOSUB` per element is the `STRCASE` shape: **2,600-3,000 cycles, about four times a normal array
read**, and the call site is three statements where BASIC wants `A(I)`.

Two blockers. The module writes `$00`, so it stays in low memory and cannot go inside a
`GP.BANKED` region; its blobs need `GP.ASM LOW` and a `#SYMFILE`. And there is no way to reach
`A(I)` syntax from a module — BASL has no operator overloading.

The library route only pays when the whole loop is in assembly, the shape `STASH` uses: BASIC works
out a row address once and assembly moves 160 bytes. Per-element access through BASIC is the losing
case, so build this as a throwaway probe of the bank arithmetic, not as the feature.

#### Route B — compiler and runtime

Declare the banking at compile time, say `GP.DIMBANK A%(n)`. The compiler already knows read from
write when it emits (`GetSetVariable` has the direction in carry), so it can use the two free slots:
`$7B` banked read, `$7F` banked write. Programs that do not use it pay nothing and the normal path
gains no test.

Per element: `ArrayConvert` 651, bank save and select 10, a six-byte stage copy about 60, restore 8
— **about 730 cycles, 1.15x a low-RAM array rather than 4x.**

Staging through a low-RAM scratch is not optional. P-code can run from a bank, so a handler must not
return with the array's bank selected. Copy in, switch back, return the scratch address. That has a
payoff the module cannot have: **a banked array works inside a `GP.BANKED` region.**

The banked flag goes in header byte 2, bits 0-4, so there is **no new type code and no
`NSSTypeMask` audit** — the roughly fifty-site audit is what makes the byte type expensive, and this
sidesteps it. The header stays in low memory at about seven bytes an array (count, flags, bank,
offset) and only the elements go to banks. The compiler needs one bit in the variable record at
declare time; bits 6-7 of the name's second byte are free.

Files: compiler `commands/dim.asm` (206), `variables/refterm.asm` (193),
`variables/readwrite.asm` (113), `storage/findvar.asm` (133); runtime `commands/dim.asm` (244),
`memory/array.asm` (210), and new banked read and write handlers. The compiler half costs a
compiled program nothing.

#### What is hard either way

**Straddle.** The window is 8,192 bytes. A `%` element at 2 bytes gives 4,096 an array bank, exact.
An untyped element at 6 bytes gives 1,365 and wastes 2 bytes a bank. Pad; do not straddle.

**The element count caps at 65,536.** Subscripts arrive through `GetInteger16Bit` and the bounds
compare is 16-bit. That is 131,072 bytes as `%`, sixteen banks, or 393,216 untyped, forty-eight.
Going past it means 24-bit index arithmetic everywhere, which is a different and much larger job.

**Strings do not bank.** A string element is a pointer into the low-memory string heap, so banking
the pointer saves nothing. Real banked strings mean fixed-width records and a fresh low-memory
allocation on every read, into a heap whose blocks never shrink. Refuse `$` in the first version.

**Copying across banks.** `memory_copy` ($FEE7) is declared in the runtime and never called, and it
does not step banks. `REDIM PRESERVE` across banks has to stage through low memory, two bank
switches a chunk; an 8K move lands near 100,000 cycles. `REDIM` without `PRESERVE` is a zero fill,
about 4 cycles a byte, so about 33,000 cycles a bank.

**`ERASE` and the bank manager.** `RELEASE` exists, so `ERASE` is: give each bank back, zero the
header. But `ALLOC` hands out the lowest free bank one at a time, so a multi-bank array needs either
a new contiguous-run allocator or a small bank list in low memory — 2 bytes a bank, which also drops
the contiguity requirement. The list is cheaper and harder to get wrong. Every bank has to be
tracked or a later `ALLOC` hands the array's bank to a scratch user, and that corruption is silent.

#### Ranked

1. **`UBOUND` on its own, first.** The count sits three bytes below what `GP.ARRPTR` returns. It
   needs no banking, works on every array that exists today, and is one keyword or one small blob at
   300-500 cycles. Cheapest useful thing here by a distance.
2. **Route B, numeric only, one dimension, `%` first.** One dimension matches the rule `GP.ARRPTR`
   already has, and `%` packs a bank exactly and takes the 3x size win.
3. **Route A only as a probe**, to prove the bank and stage arithmetic before the compiler is
   touched.
4. Budget six new opcodes at 12 bytes of core `VectorTable` against 52 bytes of cushion. Crossing
   `$2F00` costs every embedded program 256 bytes with no warning.

#### To settle before a plan

- `REDIM PRESERVE` semantics. VBA allows only the last dimension to change, which is moot at one
  dimension.
- Does `ERASE` hand the banks back or keep them for the next `REDIM`?
- `GP.ARRPTR` on a banked array should be a compile error. Confirm there is no caller that wants it.

### Overlays appended to the `.PRG` in embedded mode — DONE 2026-09-22

`GP.BANKED` compiles EMBEDDED. A banked embedded program is one file: its regions are appended to
`NAME.PRG`, and the runtime image walks them into their banks before the first BASIC statement runs.
`GP.BANKEDSTR` is still refused, for a different reason than before — see below.

The answers to the questions this entry asked:

- **A plain `LOAD` reads the whole file**, past the end of the program and on, at whatever addresses
  the bytes fall at. So the fit check is a load-time one: the regions travel between the end of the
  bank code and `$9F00`, and a build whose regions will not fit there stops with `EMBEDDED REGIONS
  LEAVE NO ROOM TO LOAD`. Nothing has to reopen a file, and nothing has to learn its own name.
- **The tail is the `.OVL` format unchanged** — per region a bank byte, a page count, and that many
  pages, then a `BXOVLEND` terminator on the last byte of the object. It is self-describing, so the
  reader needs no count. The compiler patches the page the tail lands on into the runtime image, and
  that byte is the only thing the program is told.
- **The loader is about 60 bytes**, but the image went 11,519 → 11,775, because `GPBase` was just
  under a page boundary and crossed it: `$2F00` → `$3000`, with `ObjectBase` `$3500` → `$3600`
  behind it. That is 256 bytes off the largest embedded program.

A banked embedded program also carries the whole runtime rather than the smaller core, whether or
not it calls a GP.BASIC keyword. The p-code run page has to be a compile-time constant — the region
corrections are worked out at the end of pass one, before the application is asked anything — and
`gpUsed` is not settled until that same moment. It costs 1,536 bytes of handlers a program that
banks and calls no keyword will not reach.

Five stages, one document each: `OVERLAY-EMBED-STAGE1.md` through `-STAGE5.md` in `docs/blitz/overlay-embed/`, beside
`OVERLAY-EMBED-PLAN.md`. `source/unit-tests/banktest3.py` grew an embedded half — four programs
compiled and run both ways, and two embedded-only refusals — while every test it already had stays
SHARED, which is what says the shared path did not move.

Still open, and both of them runtime work rather than overlay work:

- **`GP.BANKEDSTR` embedded.** `gp-runtime/source/commands/gpbstr.asm` turns a text slot into a bank
  by reading `GPBSTRBANKS` **at its address** — `$09F0`, the top of the shared bootstrap extension
  page. An embedded program's own code is at `$09F0`. Lifting the refusal means giving that table a
  home both readers can find.
- **`GP.ASM` inside a region** resolves its addresses against `AsmPageDelta`, which is the p-code
  base and not `$A000`. That is wrong in *both* modes and predates this work.

### Banked scratch strings — a `GP.BANKEDSTR` group used as writable storage — REVIVED 2026-09-18, raised 2026-09-11

A GUI page carries a dozen or more `LINEINPUT` fields and only one is ever being edited. Their text
does not have to sit in low RAM. Declare a `GP.BANKEDSTR` group whose literals are nothing but
spaces, one per field, each as wide as its field, and treat the records as fixed-capacity slots the
program writes into and reads back with `GP.BSTR`.

**The length byte is content; the slot width is capacity.** Poke a length of 7 into a 100-byte slot
and `GP.BSTR` allocates 7 and copies 7. Variable-length strings in a fixed slot, and no new metadata
anywhere.

**Why a BSTR group rather than a raw claimed bank:** the read is the half that cannot be hand-rolled.
Pulling a string out of a bank by hand means `A$ = A$ + CHR$(PEEK(...))` in a loop, which is the
worst pattern this string heap has — a new block per character, per
[`docs/memory/gpc-string-blocks-never-shrink.md`](docs/memory/gpc-string-blocks-never-shrink.md).
`GP.BSTR` does it in one `StringAllocTemp` and one backwards copy. Writing is the cheap direction:
`GP.STRPTR` gives the source's length byte, and a `PEEK`/`POKE` byte loop moves it. One loop per
field exit is a human-speed event even with the bank restore `PEEK`/`POKE` pay per access.

**It depends on one property**: never more than one field's text live as a string at once. That has
to hold through validation and save, not just editing — loop the fields one at a time on OK rather
than pulling them all into variables. If any path wants them all at once, the idea gains nothing.

**What it saves.** Fifteen fields at 40 characters is roughly 600 bytes of heap plus the array.
Modest for one page; several form pages multiply it and all of them are resident. The other half of
the argument is that the banked footprint is exactly what was declared and stays constant, where a
heap holding fifteen repeatedly-reassigned strings drifts its high-water mark up as lengths vary.

#### The prototype, and what would push it to a compiler command

No compiler change is needed to try it. Give the scratch group **its own bank**: then the flat index
`GP.BSTR` takes is the group index, the count at `$A000` is the slot count, and directory entry *n*
is at `$A002 + n*2`. `BANK`, `PEEK` the two bytes, add `$A0` to the high byte, and that is the
record — poke the length, then the characters.

Two things would retire the prototype in favour of a `GP.BSTRSET NAME, n, A$`:

- **A `BANK` statement disqualifies code from a `GP.BANKED` region**, per
  [`docs/memory/second-region-for-the-utilities.md`](docs/memory/second-region-for-the-utilities.md).
  So the hand-rolled loop cannot live in banked code — and banking the GUI library is the whole
  reason low RAM was worth protecting in the first place. `GP.BSTR` is safe there because its
  handler saves and restores the bank itself; the byte loop cannot.
- **The own-bank rule breaks as soon as the group shares a bank**, because then the flat index is no
  longer the group index and the group base is a compile-time fact the program cannot see. A GUI
  library that also uses BSTR for its labels lands in exactly that case.

A write handler is a mirror of
[`source/gp-runtime/source/commands/gpbstr.asm`](source/gp-runtime/source/commands/gpbstr.asm) run
backwards and needs no `StringAllocTemp`, so it is smaller than the read side — but the GP block has
already spent a 256-byte crossing on `UnaryGPBStr`, so it is not free. It should fold the slot
capacity in as a compiler-emitted constant the way the group base already is: the read side skips
bounds checking because "the compiler knows every index it emits", and that reasoning does not carry
to a write whose string arrives at run time.

#### Two facts already settled

- **The compiler does not deduplicate.** `BStrAppendString`
  ([`source/compiler/source/commands/gpbstrpool.asm:186`](source/compiler/source/commands/gpbstrpool.asm#L186))
  appends every literal unconditionally — placeholder length byte, characters to the closing quote,
  patch, bump the count. No scan, no compare, no offset reuse. So identical space-filled literals
  are distinct records and need no distinguishing character. The `" BANK MAP"` aliasing recorded in
  [`docs/memory/gp-bankedstr-literal-text-in-a-bank.md`](docs/memory/gp-bankedstr-literal-text-in-a-bank.md)
  was the conversion script's doing, not the compiler's.
- **A literal caps at 255 characters** — `inc bstrLength` / `beq _BASTooLong` in the same routine.

#### The failure mode to guard

Overflowing slot *n* overwrites slot *n+1*'s length byte, and the directory still points there, so
the next `GP.BSTR` on *n+1* allocates a garbage-sized temp and copies garbage into it. With hand
pokes the caller checks `LEN()` himself; a `GP.BSTRSET` should clamp.

#### The alternative that stores nothing

For a form where every field is fully visible, the screen already holds the text and it could be
read back off the layer with a `VPEEK` loop — no storage at all. It breaks the moment a field
scrolls wider than its display, and it still builds the string the expensive way.

#### Revived 2026-09-18, and the second caller

Wanted for the menu refactor, [`docs/blitz/GUI-MENUS.PLAN.md`](docs/blitz/GUI-MENUS.PLAN.md) § 8:
a menu's item store is the same shape as a form page's fields and meets the one-live-string
condition better, because the engine reads a row, draws it and drops it. Proposed spelling is
`GP.BPUTSTR`, a **statement** and not a function — nothing comes back, and `GP.BSTR` has already
spent the GP block's 256-byte crossing:

    GP.BPUTSTR NAME, n, A$

Argument order mirrors `GP.BSTR(NAME, n)`, group then index then value, so the two read as a pair.
`NAME` stays compile-time resolved exactly as on the read side, which is also what lets the slot
capacity be emitted as a constant beside the group base.

Open, and it is the whole question: the group must be declared with space-filled literals wide
enough for what will be written, and nothing today makes that declaration say so.

#### `MENUVERT.ITEM$()` in a group — `FILEPICK` first — reviewed 2026-09-18

Moved out of the menu plan: this is the shared engine array, not the new menu store. It can be done
with `GP.BSTRSET`. The caller declares the group, as the caller owns the `DIM` today, one `SPC(n)`
line a slot written out, row 0 included:

    GP.BANKEDSTR GM.TEXTBANK MENUVERT.ITEMS
    SPC(24)
    SPC(24)
    ...
    GP.ENDBANKEDSTR

The library changes at nine reads and two writes:

| site | now |
|---|---|
| `MENUVERT.INC.BL:399`, `:455` | draw a row, test for `"-"` |
| `MENUBAR.INC.BL:252`, `:259` | `MENUBAR.COLUMN` |
| `GUI.INC.BL:1146`, `GUI2.INC.BL:102` | width loops |
| `COMBO.INC.BL:133` | the chosen text |
| `FILEPICK.INC.BL:167`, `:254` | the two writes, to `GP.BSTRSET` |

Callers change mechanically: about 80 `MENUVERT.ITEM$(i) = X` sites in nine programs become
`GP.BSTRSET MENUVERT.ITEMS, i, X`, 34 of them in `GPBMODS`.

Costs: `GPBMODS` needs 33 `SPC` lines and `FILEPICK` 61 (`FILEPICK.MAX` is 60). The free ten rows
of an undimensioned `ITEM$` go, so every program using the engine must declare the group. Overlong
text is cut silently; 61 x (24 + 4) is about 1.7 KB of bank. Every read copies into a temporary.

The saving is heap and scales with length. Short menu items net about 6-15 B each; `FILEPICK` rows
are about 25 characters, about 2 KB for 60, and `FILEPICK.FILE$` the same again. **`FILEPICK`
first**, because that is where the saving is.

### A shared key-value bank — strings any program can store, read and save to disk — WRITTEN, not run, raised 2026-09-15

A key-value store for strings, kept in one RAM bank that every program uses, whether it is written
in stock BASIC, GPC or Prog8. A program stores a value under a key, and the next program in a
`LOAD` chain reads it back. A save to disk makes the
store outlive the session.

**Written 2026-09-15.** `KV.INC.BL` is in `GPC-BASIC/` and `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GPC-BASIC/`,
and `GP-BASIC.md` §4.20 documents it. The plan is
[`docs/blitz/KV-STORE.PLAN.md`](docs/blitz/KV-STORE.PLAN.md). Its test, `KV.EXP.BL`, has not run.
The items under *Open* below are settled there: 64 slots of 128 bytes, bank 40, a `BSAVE` image
only, and no stub.

**Why a bank.** A chain carries nothing in low RAM: `ClearMemory` runs on entry, so today the only
way to pass state is a disk file, per
[`docs/memory/load-chain-clears-memory.md`](docs/memory/load-chain-clears-memory.md). Banked RAM is
outside that clear.

**Why `GP.BANKEDSTR` does not already do this.** Its text is read-only, and it is found through
facts only the compiling program has: a group base the compiler pushes as a constant, and a slot
table in the program's own bootstrap extension page
([`source/gp-runtime/_library.asm:458-472`](source/gp-runtime/_library.asm#L458-L472)).

#### Decided 2026-09-15

- **Rewritable.** A key can be stored again with a new value.
- **An include in each program**, not a runtime handler: a plain BASL include that runs under stock
  BASIC and GPC alike, and a Prog8 module. A GPC version with a faster read can follow.
- **The bank number is fixed in advance.** `BANKMGR` only marks it used: a GPC program claims it at
  startup with `BANKMGR.CLAIM`, so the program's own modules cannot take it. `BANKMGR` is written in
  GP commands, so a stock BASIC or Prog8 program only keeps clear of the number.
- **No stub. The bank layout is the contract.** The three languages hand over strings in three
  ways: GPC's `GP.STRPTR` gives the length byte with the text after it, stock BASIC's `POINTER`
  gives the variable's internal structure rather than the text, and a Prog8 string ends in a zero
  byte. A machine-code stub that takes string addresses would need a calling convention for each.
  Each include reads and writes the bank itself instead, so no assembly is needed.
- **Fixed slots, no garbage collection.** The bank is cut into slots of one size. A rewrite
  overwrites its slot in place and slots never move, so nothing compacts.
- **Keys are 8 characters, padded with spaces**, not `#DEFINE` numbers. `#DEFINE` belongs to
  BASLOAD, so Prog8 would keep its own copy of the numbers and the two lists would drift. A slot
  number also means nothing in a saved file, and every new key would need an edit to a shared list.

#### The shape

- **A slot**, drafted as 64 slots of 128 bytes:
  ```
  slot n = $A000 + n*128
  +0..+7    key, padded with spaces; $00 at +0 marks the slot free
  +8        value length, 0-119
  +9..+127  value
  ```
- **A key** is always compared as 8 bytes and its value always starts at +8, so a slot needs no key
  length byte, and a dump of the bank is readable. The caller pads it, as in
  `K$=LEFT$(K$+"        ",8)`. A longer name is cut to 8 without warning, so `FILENAME1` and
  `FILENAME2` are the same key.
- **Key characters** are `A`-`Z`, `0`-`9` and `.`: bytes `$41`-`$5A`, `$30`-`$39` and `$2E`, which
  are the same in PETSCII and ASCII. No padded key starts with `$00`, so `$00` marks a free slot and
  a delete writes one byte.
- **Keys stay in the bank.** The include compares them there, so the store costs no index in low
  RAM. That is the cost the text import entry below spends a one-byte hash per key to reduce.
- **A lookup** compares the first byte of each slot and runs the whole 8-byte compare only on a
  match. It returns the slot number. Slots never move, so a program can keep the number and skip the
  scan for the rest of the run. A delete frees the slot, so a key is looked up again after one.
- **A store** looks for the key first and takes the first free slot when the key is missing. It
  clamps the value to 119 characters. When no slot is free, the store is refused and the include
  returns a failure flag.
- **Slot 0 is a header.** Its key is `*KVSTORE`, which no real key matches because `*` is not a key
  character. Its value holds a version byte and the slot size, so a program can tell the bank holds
  a store, and refuses one laid out for another slot size. 63 slots are left for data.
- **Save and load are one command each.** `BSAVE "KV.DAT",8,n,$A000,$C000` saves the whole bank in
  both BASICs. The stock BASIC reference says the save stops one byte before the end address
  (`docs/x16/X16 Reference - 04 - BASIC.md`, under `BSAVE`), and GPC's `BSAVE` does the same and
  puts the bank back afterwards
  ([`loadsave.asm:142-161`](source/runtime/source/system-specific/x16/commands/loadsave.asm#L142-L161)).
  `BLOAD "KV.DAT",8,n,$A000` restores it. GPC's `BLOAD` leaves the bank where LOAD stopped
  ([`loadsave.asm:87-88`](source/runtime/source/system-specific/x16/commands/loadsave.asm#L87-L88)),
  so the include selects the bank again after a load, then checks the header. Nothing runs in the
  bank, so a load cannot return into the wrong bank.

#### The includes

- **BASL, for stock BASIC and GPC.** `BANK n`, then `PEEK` and `POKE` on `$A000`-`$BFFF`. The stock
  BASIC reference says `BANK` sets the RAM bank for `PEEK`, `POKE` and `SYS`. The include uses no GP
  commands, so it compiles under GPC unchanged. It reads a value with a `CHR$(PEEK())` loop.
- **A faster read for GPC.** Under GPC that loop costs a heap block per character, per
  [`docs/memory/gpc-string-blocks-never-shrink.md`](docs/memory/gpc-string-blocks-never-shrink.md).
  A GPC version fills a buffer string in place instead. `GP.STRPTR` gives the length byte, with the
  block capacity at -2, and §3.4.5 of `GP-BASIC.md` documents filling a string and setting its
  length as supported. The fill clamps to the capacity.
- **Prog8.** A module that selects the bank and reads it directly. A Prog8 string ends in a zero
  byte, so the module converts to and from the length byte.

#### Open

- **32 slots or 64.** Both fill the 8,192 bytes of the bank exactly, with the 9-byte key and length
  at the head of each slot and the header in slot 0.
  - 64 slots of 128 bytes, as drafted above. Slot n starts on page `$A0`+n/2, at offset `$80` when
    n is odd. A value holds 119 characters, and 63 slots are left.
  - 32 slots of 256 bytes. Slot n starts on page `$A0`+n. A value holds 247 characters, and 31
    slots are left.
  - Neither holds a full 255-character string.
- **Which bank number.** Below 64, so a 512K machine has it. Not bank 1, which the runtime keeps. No
  program in the chain may name it in `GP.BANKED` or `GP.BANKEDSTR`, and nothing checks that. Check
  it against the banks the compiler uses while compiling, or a compile mid-session overwrites the
  store.
- **The disk format.** A `BSAVE` image of the bank is fast and cannot be edited by hand. The text
  format the text import entry settles on is the reverse. An import from text could serve both.
- **A stub, only if a lookup is too slow in stock BASIC.** The scan is the cost a stub would remove.
  It would take the key and value as bytes written into a transfer slot in the bank, not as string
  addresses, so one stub would serve all three languages. Agree `GP.ASM` or 64tass first, per
  [`docs/memory/ask-before-writing-asm.md`](docs/memory/ask-before-writing-asm.md).

#### Unverified

- Whether anything between one program's `END` and the next program's first statement writes to the
  fixed bank.
- Whether code in a `GP.BANKED` region can call the include. The include changes `BANK`, and a
  region loses its bank on a call out, per
  [`docs/memory/gp-banked-call-out-loses-the-bank.md`](docs/memory/gp-banked-call-out-loses-the-bank.md).
  Answered from the manual: a call out of a region is now a banked call, and its `RETURN` selects the
  region's bank again (`GP-BASIC.md` §3.12). Plan test T5 runs it.
- Which Prog8 string encoding writes the same key bytes as PETSCII and ASCII.
- Whether Prog8's `diskio` saves and loads a whole bank image once `cx16.rambank` selects the bank.

### One shared `TMP$`, instead of a scratch string per module — OPEN, raised 2026-09-09

The library declares **84 string variables**, and **eight of them are the same variable**: a
one-character landing pad for `GET`, written once and read once, in eight different modules.

| module | the variable |
|---|---|
| `FILEIO.INC.BL` | `FILE.CH$` |
| `GUI.INC.BL` | `GUI.PRESSED$` |
| `GUI2.INC.BL` | `GUI.LISTBOX.IN$` |
| `KB.INC.BL` | `KB.K$` |
| `LINEINPUT.INC.BL` | `LINEINPUT.K$` |
| `MENUBAR.INC.BL` | `MENUBAR.IN$` |
| `MENUVERT.INC.BL` | `MENUVERT.INCHAR$` |

Each costs a descriptor in the variable table plus whatever the string heap holds for it, and none
of them carries a value across a call — the key is turned into a code on the next statement and the
string is never looked at again.

A single `TMP$`, declared once and documented as "yours until the next statement, nobody's after
that", would delete seven of them. The same argument reaches further than `GET`: `GUI.BTN.HEAD$`,
`GUI.BTN.MARK$` and `GUI.BTN.TAIL$` live and die inside `GUI.BUTTON`, and `GUI.GLYPH$` inside
`GUI.GLYPHS`.

**What makes it more than a tidy-up:** a scratch name that says which module owns it is a *promise*
that the value survives, and none of these do. Naming it `TMP$` is the honest version and it is
also the cheap one.

**What has to be settled first**, because getting it wrong is a silent corruption rather than an
error:

- **The scope rule has to be one sentence and it has to be obeyed.** "Valid until the next
  statement" is enforceable by reading; "valid until you call something" is not, because a routine
  cannot see who its caller is. A `TMP$` held across a `GOSUB` that also uses `TMP$` is the whole
  risk, and `GUI.BUTTON`'s three are exactly that shape — they span a `GOSUB GUI.BTN.EDGES`.
- **It cannot be banked.** Variables are global and low-memory, so this is not affected by which
  region a module sits in — but a module in a region and a module in low RAM sharing `TMP$` is
  still two callers of one variable, and the region boundary hides the collision from a reader.
- **Measure before doing it.** Per
  [`docs/memory/measure-before-changing-code.md`](docs/memory/measure-before-changing-code.md):
  the saving is a variable-table entry each, which is small. Do the count first and decide whether
  seven of them is worth the shared-mutable-state risk, rather than assuming it is.

Related: the GUI refactor in [`GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GUI-CUA-PLAN.md`](GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GUI-CUA-PLAN.md)
touches five of these seven modules, so the two want to be sequenced — not done at once.


### `IsEmulator()` — BUILT 06/09/26, as `APPSYS.ISEMU`

**Shipped** in all five copies of `APPSYS.INC.BL`, with `GP-BASIC.md` §4.3, `GP-BASIC.GLOBALS.md`
and the regenerated `HELP-TXT`. `GOSUB APPSYS.ISEMU` sets `APPSYS.IS.EMULATOR` to -1 or 0 — a real BASIC TRUE, so `NOT` works on it
(`NOT` is `-x-1`, so `NOT 1` would be -2 and still true). `IF` itself tests non-zero, so the plain
form reads the same either way. Two `PEEK`s and
a comparison, so BASIC and not a keyword, exactly as the shape below argued.

**The register pair is `$9FBE` and `$9FBF`, and they read 49 and 54** — `"1"` and `"6"`. PROBED
rather than read off a page: the whole range was `PEEK`ed on x16emu r49 **with `-debug` and
without**, and the pair answers the same both times, so it does not depend on the debugger. The
rest of the range is not usable — `$9FB0` differs between those two runs, `$9FB8`/`$9FB9` are a
counter that moves while you read it, and `$9FBC` prints `WARN: Invalid register 9fbc` on the
emulator's own console.

**Box16 is not claimed**, on instruction: it is buggy here and was not tested. So a 1 means x16emu
and a 0 means "not x16emu", which is a real machine OR another emulator — and since `$9FA0-$9FBF`
is expansion card I/O on the real machine, a card at I/O5 could in principle answer `"16"` too.
The header says a 1 is strong and a 0 is certain rather than pretending otherwise.

`source/scratch/lineinput/EMUTST.BASL` is the check: it prints the two bytes beside the answer, so a 0 can
be told from a wrong read. **Run it both ways**: point `APPSYS.EMUSIG` at a byte that does not
read 49 and the not-an-emulator path is exercised on the emulator, which is the only way to test
it here. That caught a crunched version whose `RETURN` had ended up on the `IF` line — true on
x16emu, and on a real machine a fall-through out of the routine that died with
`OUT OF MEMORY @ $0077` on the frame stack.

The original entry follows.

Wanted so a program can behave differently under emulation: skip a timing loop that only makes sense
at 8 MHz, take the fast path in a test harness, print which it is in an about box, or refuse to run a
hardware-only routine.

**The detail is not in this tree, so establish it before writing anything.**
`docs/x16/X16 Reference - 08 - Memory Map.md` says `$9FB0-$9FBF` is *"Used by emulator"* and points
at the emulator's own README, `x16-emulator#emulator-io-registers`, for what each register does.
That page is the authority on which address answers and with what — read it, then confirm the value
by `PEEK`ing the range on a booted `x16emu` **and** checking what the same address reads as when the
emulator's debug registers are disabled, since a detector that only ever ran under the emulator has
tested one of its two answers. Note `$9FA0-$9FBF` is expansion-card I/O on real hardware, so a card
could in principle answer too.

Also decide what "emulator" means here: **Box16 is a second emulator** in this tree
(`bin/box16/`) and need not implement the same registers. A three-way answer — hardware, x16emu,
something else — may be more honest than a boolean.

Shape, once the register is known: not a keyword. It is one `PEEK` and a comparison, no loop and no
bulk data, so by the rule the GP set is built on it belongs in BASIC — a few lines in
`APPSYS.INC.BL`, which already owns "what machine am I on" questions and already costs nothing to
the programs that do not include it.

    GOSUB APPSYS.ISEMU
    IF APPSYS.IS.EMULATOR = 1 THEN ...

### `LINEINPUT` wants a character filter — BUILT 06/09/26

**Shipped** as `LINEINPUT.ALLOW$` and `LINEINPUT.DENY$`, in all four copies of the module, with
`GP-BASIC.md` §4.4, `GP-BASIC.GLOBALS.md` and the regenerated `HELP-TXT`. `FORM.EXP.BL`'s LANDING
PAD field takes digits only, set per field from a `FORM.ALLOW$()` array beside the width and the
mask. `SHIM.GUIBANK.INC.BL` needed nothing, as expected.

**The two guards are nested, not the one-line `AND` sketched below.** Written as one line each,
`DENY$` would still be asked after `ALLOW$` passed a character, so a caller that set both would get
`DENY$` deciding — the opposite of the rule the entry states. Nesting also keeps the `GP.INSTR` off
the keystroke path of every field in the tree that sets no filter, which is all of them today.

**Cost: 55 bytes of p-code**, measured as `GPBMODS` before and after (`OK CODE 19730` -> `19785`),
against an estimate of 30 here. Tokenised source grew 76 bytes, leaving 703 under BASLOAD's 38,655.
No token, no runtime byte, nothing in `GPC.BIN`.

**Six cases, twice.** `source/scratch/rename/LINTST.BASL` runs them against the banked working copy, calling
`LINEINPUT.TYPED` directly with a code and a character — no field, no keyboard, no blink — and then
once more live through `GUI.INPUT` with keys pushed by `kbdbuf_put`, because the filter runs per
keystroke inside `SHIM.GUIBANK`. `source/scratch/lineinput/LINTST2.BASL` is the same six against the unbanked
root library. No filter set leaves the field as it was; `ALLOW$` refuses without moving the caret;
`DENY$` passes everything else; both set gives `ALLOW$`; a full field still refuses; and RETURN is
still refused by the three older guards, which the filter never sees.

The original entry follows.

From §1.4 of [SIMONS-BASIC.REVIEW.md](docs/blitz/SIMONS-BASIC.REVIEW.md), which dispositions all 114
Simons' BASIC keywords and holds the other five candidates. Simons' `FETCH` restricts three things
and two of them are already here: the maximum length is `LINEINPUT.LEN` and the terminator is
`LINEINPUT.KEY`. Only the character set is missing.

**Not `LINEINPUT.MASK`.** That name is taken and means "show asterisks" — `FORM.EXP.BL` sets it from
`FORM.HIDE`. The two new inputs are `LINEINPUT.ALLOW$` and `LINEINPUT.DENY$`, both empty by default,
so an unset caller keeps today's behaviour and nothing in the tree needs touching.

Two lines in `LINEINPUT.TYPED`, under the three guards it already has:

```basic
    IF LINEINPUT.ALLOW$ <> "" AND GP.INSTR(LINEINPUT.ALLOW$, LINEINPUT.K$) = 0 THEN RETURN
    IF LINEINPUT.DENY$ <> "" AND GP.INSTR(LINEINPUT.DENY$, LINEINPUT.K$) > 0 THEN RETURN
```

**Why both, and it is not a convenience.** An allow list is charset-dependent. `TYPED` refuses
128-159 and passes 160-255, so PETSCII shifted letters arrive as `$C1-$DA` — an `ALLOW$` of
`"ABC...XYZabc...xyz"` is 53 characters and silently refuses every capital in a PETSCII field, while
being correct in ISO. Digits are 48-57 in both, so the questions split cleanly:

| Field | Spelling |
|---|---|
| Digits only | `ALLOW$ = "0123456789"` |
| Number with sign and point | `ALLOW$ = "0123456789.-"` |
| Yes or no | `ALLOW$ = "YyNn"` |
| Letters, no digits | `DENY$ = "0123456789"` |
| Filename, no punctuation | `DENY$ = ",:=*?"` |

`ALLOW$` for a closed set short enough to write out, `DENY$` for everything-except. Both set means
`ALLOW$` decides; say so in the header rather than raising an error. `GP.INSTR` compares raw bytes,
so `ALLOW$` carries both cases. Case folding is a separate question — PETSCII case is not ASCII
case, and `STRCASE.INC.BL` is the whole-string answer.

Also touched: the header's `in` block, `GP-BASIC.GLOBALS.md`, `GP-BASIC.md` §4.4, and one field in
`FORM.EXP.BL` given a digits-only `ALLOW$` so the example exercises it. `SHIM.GUIBANK.INC.BL` needs
nothing — no new entry point, so the shim table is unchanged.

**BASL only.** No token, no p-code, no runtime byte, nothing in `GPC.BIN`. Roughly 30 bytes of
p-code, and only in programs that include the module.

**Test without the keyboard.** `LINEINPUT.TYPED` is directly callable: set `LINEINPUT.K$` and
`LINEINPUT.CODE`, `GOSUB LINEINPUT.TYPED`, read `LINEINPUT.TEXT$` back. A `DATA` list of codes covers
accept, refuse, the full-field refusal and the caret position with no emulator interaction, which is
the way past `paste cannot drive a running program`. Run the banked build once afterwards, since the
filter runs per keystroke inside `SHIM.GUIBANK`.

### `STRINGS.INC.BL` wants `STR.CENTRE`

Where does a string start if it is to sit centred in a field. Simons' `CENTRE`, and the commonest
line in every dialog and title bar in the tree.

```
   in    STR.STR$   the text; TRUNCATED to STR.WIDTH if it is longer
         STR.X      left edge of the field
         STR.WIDTH  how wide the field is
   out   STR.COL    where to start printing, in STR.X's own origin
         STR.STR$
```

`STR.COL = STR.X + INT((STR.WIDTH - LEN(STR.STR$)) / 2)`, floored at `STR.X`, with a `LEFT$`
truncation first. Three lines, no screen keyword, no printing.

**IT TAKES A WIDTH, NOT A SCREEN.** The caller passes the field, so the same routine centres in the
screen, in a `GP.BOX`, in a panel or in one column of a table -- and `STRINGS.INC.BL` needs nothing
from the screen to do it. An earlier draft of this entry took a row and an attribute and printed
the result, which is what made it look like it belonged in `APPSYS.INC.BL`. It does not.

**It is not `STR.PADC`.** `PADC` returns the text with the field's spaces attached, so printing it
paints the whole field; `CENTRE` returns a column and touches nothing else, which is what a box
interior or an already-drawn background wants.

Two notes for the CALLER, not requirements on the routine:

- **Ask the KERNAL for the width, do not assume 80.** A program that centres on 80 columns and then
  runs in 40 puts its title off the screen:

  ```basic
  GP.CALL $FF5F, 0, 0, 0, 1          ' KERNAL screen_mode, carry set = report
  STR.WIDTH = GP.X
  ```

- **Text longer than the width truncates.** `GP.PRINTAT` clips nothing -- drawing off the right edge
  wraps onto the next row, so an over-long title corrupts the line below instead of looking too long.

Add it when a caller exists, on the same rule the rest of this section runs on.

### `STRUSING.INC.BL` — a number to a template. BUILT 07/09/26

**Shipped** as `GPC-BASIC/STRUSING.INC.BL`, **726 bytes** of p-code, thirty-nine assertions green
headlessly — `GPC-BASIC/USINGT.EXP.BL`. Example `GPC-BASIC/STRUSING.EXP.BL`. Documented at
`GP-BASIC.md` §4.10.

```
STR.USING       in  STR.USING.NUM  STR.USING.MASK$   out  STR.USING.STR$
STR.USING.FIX   in  STR.USING.NUM  STR.USING.DP      out  STR.USING.STR$
```

Mask: `#` optional digit, `0` forced, `.` the point, `,` thousands, a leading `+` or `-` for the
sign column, and `*` filling the field on overflow. That is BASIC 7.0's `PRINT USING` mask less
the four characters that earn nothing here — `$` floating currency, a trailing sign, `^^^^`
exponential, and `=` / `>`, which justify a **string** and are `STR.PADC` and `STR.PADL`. The
first two are cheap (~25 and ~50 bytes) if a caller ever wants them.

**What the build settled, none of it guessable from the old spec:**

- **`STR$` cannot be asked for decimal places, and a fixed-decimal mode was tried and reverted.**
  `FloatToString` (`source/ifloat32/source/utility/float/tostring.asm:21-27`) takes *significant
  digits*; passing decimal places printed `12345678.9` as `12345678.8984375`. It also trims
  trailing zeros (`12.30` → `"12.3"`) and drops the leading zero of a pure fraction (`" .5"`). So
  the fraction cannot be read out of `STR$` at all — the digits come from a scaled integer.
- **That scaling is exact, and it sets the ceiling.** The mantissa is a true 32-bit integer at
  exponent 0, and `^` with a whole exponent is repeated multiplication, not logs
  (`source/polynomials/source/unary/power.asm:41-45`). But `STR$` turns over to E notation at 1e9,
  so the scaled value must stay under it: **two decimal places reach 9,999,999.99**, five reach
  9,999.99999. Past that the field stars rather than printing something wrong.
- **Its own module, not a routine in `STRINGS.INC.BL`.** 726 bytes is more than the whole BASIC
  half of `STRINGS`, and every includer would pay it — the `CRUNCHER` +493 measurement below is
  the same lesson. The prefix `STR.USING.` is a sub-prefix of `STR.`, on the `FILE.DIR.` pattern,
  so the module-level scan still works.
- **`STR.USING.FIX` alone is 205 of the 726**, measured by compiling it on its own. If per-routine
  elimination ever lands, that is the split.
- **`STR.USING.DP` is an output of `STR.USING` and an input to `STR.USING.FIX`** — the mask
  carries the count. Alternating the two routines means setting it again every time.

**Not a keyword, and the numbers say why.** The GP block has ~200 bytes of slack (GP code ends
≈`$3C37`, `ObjectBase` is `$3D00`); a formatter is 150-250, so it lands on the page boundary and
crossing it costs **+512 bytes off every GP program**, charged twice. A new opcode also costs 2
bytes of vector table in *every* compiled program and forces an `RT_ABI` bump that invalidates
every compiled shared-mode program. It could not be a composite either — those may not loop.

### A screen-rectangle move and scroll

§1.1 of the review, and the largest gap it found. `docs/memory/scrolling-a-screen-region.md` lists
three workarounds and opens with "There is no `GP.SCROLL`". Simons' spends five keywords —
`MOVE`, `LEFT`, `RIGHT`, `UP`, `DOWN` — on one operation: move a rectangle by a signed row and column
delta. One routine covers all five.

```
   in   the rectangle, plus a signed row and column delta
```

`GP.ASM` in a new module, not a keyword: the GP block is 1,970 B against a 1,536 B target and every
program with one `GP.` keyword pays for all of it. **Standing order — agree the assembly before
writing any.**

- VERA-to-VERA `memory_copy` at `$FEE7`, one call per row. `r0`/`r1` hold `$9F23`/`$9F24` and `r2`
  the byte count; the KERNAL does not increment pointers inside `$9F00-$9FFF`.
- A cell is two bytes, so a column delta of `n` is `2 * n` bytes.
- Copy rows in the order that does not overwrite the source — top-down or bottom-up depending on the
  sign of the row delta.
- `BMX.PALCOPY` in `GPC-BASIC/BMX.INC.BL` is the worked example. `STASH.WALK` has the row-address
  arithmetic, which asks VERA for `L1_CONFIG` and `L1_MAPBASE` rather than assuming the mode.
- The newly exposed row or column is the caller's to fill.

**Verify by reaching one position two ways**, sliding and repainting, then comparing cells with
`VPEEK` including attributes. A slide that lands one row out looks like a working scroll.

### `FCOL` and `INV` — recolour and invert a rectangle

§1.2 of the review, and the highest value per byte in it. `GP.FILL` writes the character and the
colour together, so neither of these can be spelled with it. Every menu highlight, selected editor
row and greyed-out item wants exactly one of the two.

- Writes to the odd plane only: the address is `x * 2 + 1` and VERA's address increment of 2 does the
  stride, so it is one pass per row with no read-back.
- `INV` swaps the two nibbles of each attribute byte. `LINEINPUT` already computes that inversion in
  BASIC for its cursor.
- Estimate 60-100 B, `GP.ASM`, in the same module as the rectangle move above — **and the same
  standing order applies: agree the assembly first.**

### `FILEIO.INC.BL` and `FILEDIR.INC.BL` — BUILT 06/09/26

**Shipped** as `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GPC-BASIC/FILEIO.INC.BL` (**833 bytes**) and
`FILEDIR.INC.BL` (**435 more**, and it BANKS — see below). The 900/878 written here before were
guesses; both are measured from the map now. 33 assertions green headlessly — `source/drive/FILEIOT.BASL` and
`source/drive/FILEDIRT.BASL`. Not yet promoted to the root `GPC-BASIC/`, and not yet wired into
`GPBMODS`'s DATA panel.

In: `FILE.STATUS` `EXISTS` `DELETE` `RENAME` `COPY` `MKDIR` `CHDIR` `UP` `GETPATH` `SAVEARRAY`
`LOADARRAY`, and `FILE.DIR.INIT` `.OPEN` `.NEXT`. **Both modules need a `#SYMFILE`** — `FILE.TOPET`
is a `GP.ASM` blob, and so is the directory reader.

**FILEDIR NOW BANKS — 07/09/26.** All 435 bytes of it live in a `GP.BANKED` region. It was not
split; the four `BANK` statements moved out of BASIC and into the two `GP.ASM` blobs, which take the
data bank at entry and put the caller's back at every exit. `FILE.DIR.BANKHOLD` and
`FILE.DIR.OWAS%` went with them, which is why the module got 72 bytes SMALLER doing it.

- **The gate was the disk KERNAL.** `FILE.DIR.OPEN` runs `OPEN`, `INPUT#` and two `CLOSE`s, and
  banked, that p-code is fetched from `$A000` while they run. Probed on the machine with a `GP.ASM`
  reader of `$00` — `PEEK(0)` cannot see it — and all three leave the RAM bank alone. That extends
  `kernal-preserves-ram-bank`, which covered only the screen calls.
- **The old "78% cannot move" was a line count of `REM` assembly.** `FILE.DIR.FILL` and
  `FILE.DIR.STEP` are blobs: 16 and 12 bytes of p-code, not 93 and 112 lines. A blob body never
  occupies a region either way.
- **The restore is load bearing, not tidiness.** Control returns to banked p-code at `$A000`, so a
  blob leaving the data bank selected would have the interpreter fetch its next byte from it.
- **A banked build does not preserve the caller's RAM bank**, because a `SHIM.GUIBANK` shim leaves its
  own selected. The blobs preserve the bank they are entered with; the shim in front does not.
- `FILE.DIR.BNK%` carries the bank into the assembly, because `{FILE.DIR.BANK}` is an untyped
  variable — a 6-byte float slot, where `LDA` reads the mantissa and works only by accident.

**What the build settled, none of it guessable from the spec below:**

- **The command rides on the `OPEN`.** `OPEN 15,8,15,"S:NAME"` sends it, so there is no `PRINT#`
  in `FILEIO` at all — one statement shorter per routine, and off the runtime's channel-output
  path. The `GP.DO` file-I/O bug **did not reproduce** through it (`T21`).
- **`FILE.RENAME` onto an existing name answers 62, not 63.** Measured with both files confirmed
  present. There is no error code meaning "target exists", so ask `FILE.EXISTS` first.
- **The last row of a file arrives with `ST` already set**, because its terminating CR is the last
  byte — testing `ST` before storing loses it, and a four-row file reads back as three.
- **Every listing starts with the volume line**, which parses exactly like a file. A three-file
  pattern answers with four names unless it is skipped.
- **A non-fatal device probe exists, and it is not `OPEN`.** Built as `FILE.DEVSCAN`, proven on
  R49, then **removed** — kept here because the technique is the useful part. A plain `OPEN` on an
  absent device is fatal (`CommandXOpen` branches on the KERNAL's carry, and there is no `TRAP`),
  but `GP.CALL` to LISTEN ($FFB1, A=device) / SECOND ($FF93, A=111) / UNLSTN ($FFAE) then reads the
  answer in `ST`: present 0, absent 128, repeatably, and the bus opens normally afterwards. prog8
  abandoned the same test, but it read `READST` at the top of `status()` where the value was stale;
  this reads a transaction it just performed.
- **`V` (validate) is a documented no-op** returning `00, OK`. Dropped, not deferred.
- **`FILE.COPY` cannot cross devices.** `DOS "C:new=old"` copies only within one drive, so a
  copy between devices has to go through memory. Worth knowing before someone finds out with a
  half-written file.

**Still open, and now specified rather than guessed:**

- `FILE.SEEK` / `FILE.TELL` / `FILE.SIZE`. **CMDR-DOS has no `REL` files** — the feature
  table lists them "not yet". The equivalent is `,?,M` open mode plus the command-channel `P`
  (position) and `T` (tell) calls, and chapter 13 gives it in BASIC:
  `OPEN 15,8,15,"P"+CHR$(2)+CHR$(0)+CHR$(1)+CHR$(0)+CHR$(0)`. **`T` returns the position AND
  the file size**, which is what Save As wants without a directory read. Three traps, and the
  header of `FILEIO` carries them: the data channel's secondary address must equal the `P`/`T`
  channel argument (which is why `FILE.CHAN` is 14 for both); `T` is R48+ and `FL` R49+; and the
  manual's `VAL("$"+MID$(A$,10))` does NOT work here, because `VAL` stops at the first
  non-numeric character.
- `FILE.APPEND`, `FILE.SIZE`, `FILE.TYPE`, `FILE.FAST` (`U0>B`), `FILE.LOCK`/`UNLOCK` (`F-L`/`F-U`),
  `FILE.DISKCHANGE` (`G-D`), `FILE.MOUNT` (`I`), `FILE.RMDIR` (`RD`) — reviewed, not selected.
- **The split, if `FILEIO` is ever too heavy**: `SAVEARRAY`/`LOADARRAY` are 364 of its 1,075 bytes.
- **`FILEDIR`'s no-MACPTR fallback is untested** — no device on this machine refuses `MACPTR`.

### A text import for the key-value bank — text out of low RAM, an index in it

The name `KV.INC.BL` went to the shared key-value bank above (2026-09-15). This entry is now its
text import, done later with the `INI.INC.BL` work.

Asked 2026-09-06. **A program's string constants are the one thing it pays for twice**: once as
p-code, and again as a heap block the moment they are assigned, at `max(10, len * 1.5) + 3` bytes
each. A program with a lot of text — prompts, help, messages, tables — spends its workspace on
words. The module holds the text somewhere else and hands back one value at a time, keyed by name.

**See the shared key-value bank entry above** (raised 2026-09-15). It is the same store kept in one
bank for a whole `LOAD` chain, with the keys kept in the bank so they cost no low RAM. If it
lands, this module becomes its loader for text files.

**Read it ONCE, into a bank, and serve from the bank.** `GPC-HELP` is the cautionary tale and the
measurement already exists: its `.HLP` is re-read from disk on **every keypress**, and that read IS
the scroll cost — the cell move was 4% of it. "Load as needed" must mean *as needed from a bank*, not
as needed from a disk, or the module is slower than the arrays it replaces.

**The index is the real cost, and it is workspace.** An offset table is 3 bytes an entry — bank,
offset lo, offset hi — and that part has to be resident. **The keys must NOT be**, or the module
gives back most of what it saved: keep a one-byte hash of the key in RAM, and confirm the hit against
the key text in the bank. 300 keys is then 1,200 bytes resident against however much text.

| Routine | in | out |
|---|---|---|
| `KV.OPEN` | `KV.FILE$` `KV.BANK` `KV.MAX` | `KV.N` `KV.ERR` |
| `KV.GET` | `KV.KEY$` | `KV.VALUE$` `KV.OK` |
| `KV.AT` | `KV.I` | `KV.KEY$` `KV.VALUE$` |
| `KV.SET` | `KV.KEY$` `KV.VALUE$` | `KV.OK` — decide whether it exists at all |

**The file format has to be settled first, and it should be the one `LINPUT#` reads.** One record a
line, key and value separated by the first `=` or a tab. `LINPUT#` is **10.5x** `GET#` (the editor's
loader) and that margin is what makes a whole-file load at startup acceptable — but it **stops on a
NUL**, which is the loader's documented trap, so a value cannot contain one. `ST = 66` on a missing
file and stays there for ever, so check the name before opening it, with `FILE.EXISTS` from
`FILEIO.INC.BL`.

**The `REL` question is answered: there are none, and random access is the `P`/`T` command-channel
calls** — see the `FILEIO` entry above. Until those are built there is no seek, so a per-lookup disk
read is O(lines) and re-opens the file every time; the banked version is then the only sane design
and the file is purely a load format.

**Sizing.** One bank is 8,192 bytes of text. Past that the bank belongs in the index entry (which is
why it is 3 bytes and not 2), and `KV.OPEN` fills consecutive banks — no record straddles a boundary,
so the last few bytes of a bank go to waste rather than into an allocator.

**It is not `STASH`.** `STASH` stores a rectangle of screen cells at a fixed stride; this is
variable-length text found by name. The one thing to borrow is `ED-MENUS.BASL`'s conclusion that a
small fixed set does not need an allocator — but a config file is not a small fixed set.

### `INI.INC.BL` — a config file a program can read and write

Asked 2026-09-06, and the natural pair to `KV.INC.BL` above: **`INI` parses, `KV` stores.** If the
store lands first this module is thin — walk the file once, prefix each key with its section, hand
the pairs to `KV`. If it does not, `INI` reads the file on demand and is a different, worse module.
Build them in that order.

`[section]`, `key=value`, `;` or `#` to end of line as a comment, blank lines ignored.

| Routine | in | out |
|---|---|---|
| `INI.LOAD` | `INI.FILE$` | `INI.N` `INI.ERR` |
| `INI.GET$` | `INI.SEC$` `INI.KEY$` `INI.DEF$` | `INI.VALUE$` |
| `INI.GET` | same, numeric default | `INI.VALUE` |
| `INI.PUT` | `INI.SEC$` `INI.KEY$` `INI.VALUE$` | `INI.OK` |
| `INI.SAVE` | — | `INI.ERR` |

**Reading is the easy half. WRITING is where these modules go wrong**, and the failure is silent: a
naive rewrite emits only the keys it knows and quietly eats every comment, every unknown key and the
file's order — so two programs sharing one `.INI` destroy each other's settings. The correct shape is
a copy, not a dump: read the original line by line, echo each line out to a temp file, substitute the
value on the one line being changed, append anything never seen at the end of its section, then
delete and rename. That needs `FILE.DELETE` and `FILE.RENAME`, **and both are in `FILEIO.INC.BL`
already**, so this no longer waits on a module landing first.

**Parsing details to decide, not discover:**

- **Split on the FIRST `=` only.** A value may contain one; a key may not.
- **A comment character inside a value is not a comment.** Either strip trailing comments and forbid
  `;` in values, or do not strip them at all. Pick one and write it in the header — the half-way
  version is the bug.
- **Trim whitespace around the key and around the `=`, but decide about the value.** Leading spaces
  in a value are sometimes deliberate. The trims are `STR.TRIM` / `STR.LTRIM` / `STR.RTRIM` in
  `STRINGS.INC.BL`, which `INI` wants anyway for `STR.SPLIT` -- so this one is free.
- **Case.** Sections and keys case-insensitive is what everyone expects, and it costs either
  `STRCASE.UPPER` -- a second module, 87 bytes -- or a hand-written compare. Values are
  case-sensitive.
- **Use `STR.SPLIT`.** `STRINGS.INC.BL` has it. Do not write a second splitter. Note that the module
  is `GP.ASM` now and therefore drags a `#SYMFILE` requirement into any program that includes it.

**Callers waiting.** The editor's theme, tab width and last-opened file; `GPC-HELP`'s starting topic.
**Leave `GPC`'s own control file alone** — `control.asm` reads exactly four 256-byte lines and
`CFLineCount = 4`, with the blanking loop depending on that; an `.INI` face on it is a different job
and a byte-counted format is not one to make friendly.

### Error trapping, BASIC 3.5 style — `TRAP` / `ER` / `EL`

A compiled program has no error trap. A disk error inside an application ends it, and the `FILES`
module above can only report what it asked for — it cannot catch what goes wrong inside a `LOAD`, a
`PRINT#` or an array index. This is the largest open item in the tree.

**Take the 3.5 / 7.0 design, not Simons' `ON ERROR`.** It is four pieces and each one is small:

```
TRAP <line>       arm: send control there on the next error
TRAP              disarm
ER  EL            the error number, and the line it happened on
RESUME [NEXT]     retry the statement, or carry on past it
```

**Why it fits a compiler where `CGOTO` does not.** `TRAP` names a target that exists at compile time,
so it resolves exactly like a `GOTO` and `FixBranches` already knows how. Nothing has to survive as a
line number at run time.

**Build it in two halves and ship the first one on its own:**

1. **`TRAP`, `ER`, `EL`, and a `GOTO` out of the handler.** The runtime's error path prints and stops
   today; it grows a vector holding the armed handler or zero, stores the number and line, and jumps.
   The handler leaves by `GOTO`, which the `.unwind` opcode already makes safe out of any block. That
   alone buys "a disk error does not kill the program", which is the whole point.
2. **`RESUME`.** Needs the p-code IP of the failing statement, and `RESUME NEXT` the IP of the one
   after it, both recovered with a stack that an error left mid-expression. That is the expensive
   half and nothing needs it to be useful.

`ER` and `EL` are value words like `GP.A` — tokens, not variables, because nothing lets the runtime
write a variable by name. `ERR$(n)` can come later off the message table the runtime already carries.

**The runtime half is assembly, so agree it before writing any.** Costs: two value-word tokens, one
system token for `TRAP` with its operand, and a handful of runtime bytes on the error path.

### `GUI.INC.BL` message box — DONE, as `GUI.SAY`

`GUI.YN`, `GUI.MENU` and `GUI.TEXT` all ASK something. There was no way to just **say** something
and wait for an acknowledgement, which is the commonest dialog an application has: "wrote 34 lines
to EXAMPLE.BL", "not found", "this topic has no code to export". `GPC-BASIC-TOOLS-SRC/GPC-HELP` wanted one
three times and faked it with a one-item `GUI.MENU` whose only row was `   OK   `, which worked and
read like the workaround it was — and dragged `MENUVERT` in for a dialog with no menu in it.

**Shipped 2026-09-04 as `GUI.SAY`**, taking the `GUI.MSG$` / `GUI.MSG2$` / `GUI.TITLE$` the others
take and `GUI.HINT$` for the button's label. RETURN, SPACE, ESC and STOP all close it: there is one
outcome, so there is nothing for a second key to mean.

**Not `GUI.MSG`, because a label and a variable share one namespace** and `GUI.MSG$` is an input —
`DUPLICATE SYMBOL`, and the `$` does not separate them. `GUI.TEXT`/`GUI.INPUT$` had already been
through this; the header says so.

### `GUI.YN` — let the caller name the two buttons

**Half done.** `&` in a label now marks the accelerator (`"&SAVE"` answers to S), and `GUI.SAY`
already takes its label from `GUI.HINT$`, so a caller can say `< DISMISS >` today. `GUI.YN` cannot:
it overwrites `GUI.BTN.ONE$` / `GUI.BTN.TWO$` at the top from `GUI.OKCANCEL`, so the two choices are
YES/NO or OK/CANCEL and nothing else — even though everything below now reads the keys back off
whatever was drawn, so `< SAVE >` / `< DISCARD >` would work the moment the labels got through.

The shape to decide: a third `GUI.OKCANCEL` mode reading caller-set labels, or a `GUI.BTN.CUSTOM`
flag that says "leave what I put there alone".

**The trap is stickiness**: every input in this library persists, so a caller that sets labels once
sets them for every dialog afterwards. `GUI.SAY` already clears `GUI.HINT$` for exactly this reason,
and whatever gets added has to do the same — or the "not found" box ends up offering
`< DISCARD >` because something else did.

### `GUI.TEXT` draws two buttons and never says which keys press them

Reported 2026-09-04, from `GPC-BASIC-TOOLS-SRC/GPC-HELP`'s find box: **"no idea that ENTER and ESC are valid."**

The dialog paints `< OK >` and `< CANCEL >` two rows under the field, and neither one can be
pressed. There is no `&` on either label, deliberately — every printable key belongs to the field,
so an `O` types an `O` rather than closing the box — which leaves two buttons that look like
answers and answer to nothing. The library version this diverged from printed
`ENTER = OK    ESC = CANCEL` dimmed under the field and lit the two key names; the buttons replaced
that line and took the sentence with it.

**The header already claims the fix that is missing**: "the hint line below already says so." It
does not — and whatever replaces it should take that comment with it.

**No `&` accelerator can work here**, which is why this is awkward at all: every printable key
belongs to the field, so an `O` types an `O`. The key names have to be WRITTEN, not marked.

Four shapes, worked out 2026-09-04:

**A — a legend in the bottom border, and the pick.** `GUI.OPEN` already writes the title INTO the
top edge (`GP.PRINTAT GUI.TITLE.LEFT, GUI.TOP, " " + GUI.TITLE$ + " "`), so the bottom edge at
`GUI.TOP + GUI.HEIGHT - 1` is the same trick, proven in the same routine:

```
+-------- Find --------+
|                      |
|  [_________________] |
|                      |
+- ENTER=OK  ESC=CANCEL +
```

` ENTER=OK  ESC=CANCEL ` is 22 cells and a 20-character field gives a 24-wide box, so it **costs no
rows and no width**. The buttons go away, which is the actual win: nothing that looks pressable is
unpressable. Keys lit in `THEME.WARN`, as the button accelerator already does.

**B — put the key in the label.** `< ENTER=OK >` and `< ESC=CANCEL >`, two string assignments;
`GUI.BUTTON.SIZE` measures labels already so the box resizes itself. Costs 30 cells against today's
20. The five-minute version if A turns awkward.

**C — buttons with the key names on a row underneath.** Costs a row and says it twice. Skip.

**D — make them real: TAB moves focus, ENTER presses the focused button.** The honest GUI answer.
`LINEINPUT` already hands TAB back as an exit key and `GUI.TEXT` swallows it to re-enter the field,
so the pieces exist: a focus index, the focused button drawn in the hilite attr, ENTER presses it.
Real work, but it is the machinery a multi-field form needs anyway — and that is where
"`GUI.YN` — let the caller name the two buttons" is already heading.

Consistency: `GUI.YN` needs nothing (its labels ARE the keys, Y and N lit), `GUI.SAY` takes its one
label from `GUI.HINT$`, so if A lands it should probably serve all three. Whatever is chosen belongs
in the diverged copy AND the master.

### A shared keyboard drain — BUILT 06/09/26, as `KB.INC.BL`. A shared `GETKEY` — no

**Shipped** as `KB.INC.BL`, a module of one routine, with `GP-BASIC.md` §4.9, the globals
register and the regenerated `HELP-TXT`. `GPC-HELP` and the cruncher both call it; their own
`HELP.CLEAR.KB` and `CX.CLEARKB` are gone.

**It went into `APPSYS` first, and came back out the same afternoon.** The entry below argues
for `APPSYS` over `GUI`, and that part is right — but `APPSYS` is the SCREEN module, a drain is
not screen, and putting it there taxed all eight `APPSYS` includers 24 bytes while still leaving
the two programs that actually wanted it unable to reach it cheaply. A module of its own is
reachable by anything: `CRUNCH.BASL` includes `GPB.INC.BL` and now `KB.INC.BL`, and nothing
else.

**Two corrections to the entry below.** There were only TWO copies, not three: `CX.FLUSH` in
`CRUNCHER.BASL` is not a keyboard drain at all, it flushes a pending output line to disk. And the
reason `GPC-HELP` carried one is not the modal dialog: a HELD ARROW repeats faster than a page is
drawn, so without the drain the queue keeps scrolling after the key has been let go. Both reasons
are in the header now.

**Measured, and it is free.** `GPC-HELP` compiles to `OK CODE 11173`, the same as before the
routine moved anywhere; `CRUNCH.BASL` is byte for byte what it was, `OK CODE 1733` both ways.
The module costs a program that includes it and never calls it about 24 bytes of p-code, and
nothing at all to a program that does not include it — which is the whole argument for a module
of one routine over a routine in a module of eight.

`source/scratch/lineinput/KBTST.BASL` is the test: a key pushed with `kbdbuf_put` and NOT drained comes
back from `GET` (the control, without which the rest proves nothing), three pushed and drained
leave `GET` empty, and a drain of an already empty buffer returns rather than waiting.

The original entry follows.

**`CLEARKB` is worth it.** Three copies exist already and they are the same four lines:
`CX.CLEARKB` and `CX.FLUSH` in the cruncher, `HELP.CLEAR.KB` in `GPC-HELP`. It has no per-caller
variation and it has a real trap behind it: a modal dialog that opens with a keystroke still in the
buffer answers itself and vanishes before the user sees it, which reads as the dialog not appearing
at all. That is worth one routine everybody calls.

**`GETKEY` is not.** BASIC 7.0 has it, and as a shared BASL routine it would be a `GOSUB` that does
less than the loop it replaces. Every wait in this library does something while it waits:
`LINEINPUT` blinks a cursor off `TI`, `MENUVERT` and `MENUBAR` repaint the highlight, `GUI2` scrolls
the list. A shared version would need a callback and BASL has no callbacks, so each caller would go
back to its own loop anyway — and a module compiles whole into every includer whether it is called or
not.

**Where it goes is the one decision.** `APPSYS.INC.BL` rather than `GUI.INC.BL`: it is the screen
etiquette module, `MENUVERT` and `LINEINPUT` both want the drain, and neither should have to pull the
dialog library in to get it.

### `GUI.SHADOW` — a drop shadow on the dialog boxes

A flag, default off, that darkens the row under the box and the two columns to its right, so a dialog
lifts off what it covers. One extra input on every `GUI.*` box; nothing else in the interface moves.

**The trap is the stash, not the drawing.** `GUI.SAVE` stashes exactly `GUI.LEFT`, `GUI.TOP`,
`GUI.WIDTH`, `GUI.HEIGHT` and `GUI.RESTORE` puts that rectangle back. A shadow is drawn OUTSIDE that
rectangle, so it survives the close and the screen keeps a dark L where a dialog used to be. The
stash has to grow to `WIDTH + 2` by `HEIGHT + 1` when the flag is set, which also costs bank: a cell
is two bytes, `STASH` holds 4,094 of them and refuses `W > 128`.

**And it has to clamp.** `GP.FILL` and `GP.BOX` clip nothing, so a dialog against the right edge
wraps its shadow onto the next row, and one at the bottom writes past the end of the screen map. Trim
the shadow to the screen rather than moving the box.

Two ways to draw it, and the good one is waiting on the entry above:

- **Recolour.** `FCOL` over the L, keeping the characters underneath and dropping them to a dark
  attribute. This is what a shadow means and it is why *`FCOL` and `INV`* is worth building.
- **Solid.** Two `GP.FILL`s of spaces in black. Works today, costs nothing, and rubs out what it
  covers rather than shading it — acceptable, because the stash restores it.

Build the solid one only if the recolour is not coming soon; they have the same interface and the
same stash change, so the second one is a two-line swap.

### Buttons — decide whether the library adopts them

`GPC-BASIC-TOOLS-SRC/GPC-HELP/GPC-BASIC/GUI.INC.BL` is a **deliberately diverged copy**: the answers are drawn
as `< OK >` in the panel's own attribute with the nibbles swapped, where the library still prints a
dimmed hint line with one letter lit. `GUI.BUTTON`, `GUI.BUTTON.SIZE`, `GUI.BUTTON.WIDE`,
`GUI.BUTTON.ROW` and `GUI.BTN.PAIR` are the routines; `GUI.YN`, `GUI.TEXT` and `GUI.SAY` call them.
`GUI.YN.MARK` was deleted — the hint line it repainted does not exist in this copy, and a BASL
module has no dead code elimination.

**`&` marks the accelerator**: `"&OK"` draws `< OK >` with the O lit and answers to O or o. The `&`
is neither drawn nor counted in the width, and it is the only place the key is written down.
`GUI.TEXT` has none on purpose — there every printable key belongs to the field.

It is out here rather than in `GPC-BASIC/` so the look can be seen running before every dialog in
the tree changes. **The decision to make**: adopt it into the library (which changes
`GPC-BASIC-TOOLS-SRC/editor`, `GUI.EXP.BL` and `MENU.EXP.BL`), put it behind a `GUI.BUTTONS` flag defaulting
off, or drop it and re-sync the copy.

The colour is worth keeping either way: the button attribute is `GUI.PANEL` with foreground and
background traded, **not a new `THEME` role**, so it cannot come out invisible in a palette nobody
tested and `THEME.SLOTS` does not have to grow.

One thing it takes away: `GUI.YN` no longer reads `GUI.HINT$`, because "the first Y and the first N
in the line are lit as the keys" has nothing to light when the row is two buttons.

### A charset comparison, and what each one costs

`GPC-BASIC-TOOLS-SRC/GPC-HELP` went PETSCII → ISO → CP437 in one sitting, because the trade-offs are not
written down anywhere and each one had to be rediscovered. They should be, once, with a screenshot
of each:

| | lower case | line drawing | what it costs |
|---|---|---|---|
| PET upper/graphics (2) | no | yes | nothing — the machine boots in it |
| PET upper/lower (3) | yes | yes | a byte is not its own tile index, so every BASLOAD literal is case-swapped unless the font is re-indexed — and the re-order buries the frame glyphs |
| ISO-8859-15 (1) | yes | **none at all** | one control code, then frames fall back to `+ - \|` |
| CP437 (7) | yes | yes | `SETCHR 7` plus one `POKE`. **R47 and later only** |

**CP437 looks like the answer for any GP.BASIC program wanting both**, and nothing in the tree used
it before GPC-HELP. Worth a `CHARSET.EXP.BL` that draws the same box and the same sentence in all
four and reads the cells back with `VPEEK`, the way `ISO.EXP.BL` already does for one of them — and
worth a paragraph in `GP-BASIC.md` §3.7, which currently documents the ISO case and stops.

Also unmeasured: whether the **thin** variants (4, 5, 6, 9, 11) are better at 80 columns, and what
`screen_set_charset` costs in jiffies — it uploads 2 KB to VRAM, so it is not free, and a program
that switches per dialog would notice.

### How much of the GUI library fits in a bank?

`GPC-BASIC-TOOLS-SRC/GPC-HELP` compiles to 10,474 bytes of p-code (23,530 embedded) and has **2,458 bytes of
workspace left** — and it holds nothing but its index; the topic text lives in RAM bank 9 precisely
because there was no room to keep it on the heap. The GUI stack is what ate it: measured on this box,

**Measured exactly 2026-09-04**, from the compiler's own map file (`compile_shared.py SRC OBJ MAP`
writes address-per-line; `HELP.SRC.SYM` says which file each line came from), on the real GPC-HELP
build — 10,474 bytes of p-code:

| | p-code bytes |
|---|---:|
| `HELP.BASL` itself | 5,148 |
| `GUI.INC.BL` | 2,147 |
| `MENUVERT.INC.BL` | 1,122 |
| `LINEINPUT.INC.BL` | 704 |
| `STASH.INC.BL` | 376 |
| `THEME.INC.BL` | 226 |
| `APPSYS.INC.BL` | 88 |
| `STRCASE.INC.BL` | 26 — it is a `GP.ASM` blob, and the `REM` lines carrying it vanish |
| **the GUI stack** | **4,575** |

And inside `GUI.INC.BL`, which is the surprise:

| | p-code bytes |
|---|---:|
| the box machinery — `GUI.OPEN`/`CLOSE`/`SIZE`/`FRAME`/`BUTTON*`/`SCREEN` | **1,322** |
| `GUI.YN` | 311 |
| `GUI.TEXT` | 220 |
| `GUI.SAY` | 180 |
| `GUI.MENU` | 114 |

**All four dialogs together are 825 bytes; the box under them is 1,322.** So splitting the module
into per-dialog includes — the obvious first idea, since a BASL module has no dead code elimination
and the include IS the granularity — is worth a few hundred bytes at best. It is not the lever.

The levers, measured, biggest first:

- **`MENUVERT` is 1,122 bytes for two pickers of at most 12 items.** `GUI.MENU` is only 114 because
  all the work is out in the module, and 601 of those 1,122 are keyboard machinery —
  `.KEYED` 204, `.HOTFIND` 162, `.HOTKEY` 110, `.PADKEY` 86, `.PADREAD` 39 — for hotkeys and
  padding neither picker uses. A purpose-built list inside `GUI` (draw N rows, up/down/RETURN/ESC)
  should be 250-350, so **net ~800 bytes**. Same reasoning that already dropped `GUI2`'s 1,618.
- **`LINEINPUT` is 704 for one find box**, 261 of it `.KEYED` — full line editing, cursor, insert,
  rubout, HOME/END. A 20-character field with backspace is maybe 150. **~500 bytes.**
- **The box machinery itself, 1,322, plus `STASH`'s 376**, is the floor. Nothing in it is
  optional: it fills, frames, titles, sizes, centres, saves what it covers and puts it back.

Worth saying plainly: **`HELP.BASL`'s own 5,148 bytes are bigger than the whole GUI stack minus
`MENUVERT`.** If the goal is workspace for THIS program rather than a smaller library, its own code
is the larger target.

**The library's strings are not the lever either.** `GUI`, `MENUVERT` and `LINEINPUT` hold 116
quoted characters between them, 97 and 8 and 11. At the rates measured in *The MENU string arrays
live in banked RAM* below, that nets under 200 bytes before any accessor code, against an editor
measurement that broke even on 249. The library is code, and the question is whether code can move.

**Answered 2026-09-05, from the runtime sources: p-code runs from the window.** `codePtr` is a
16-bit zero-page pointer and every fetch is `lda (codePtr),y` (`00runtime.asm:130`), so the
interpreter has no opinion about what is behind `$A000`.

- Control flow is PC-relative. `PerformGOTO` adds a signed 16-bit offset to `codePtr`
  (`goto.asm:35`) and `GOSUB` runs the same code, so a blob's internal branches survive a copy to
  any address. No relocation.
- The frame stack does not collide with the window. It is `FrameStackPages = 16` growing down from
  the workspace floor in low RAM (`00runtime.asm:51`). Variables, arrays, the string heap and DATA
  are low RAM as well, and a routine executing in the window reaches all of them unchanged.
- The saved return position is 2 bytes at frame offset +2/+3 (`location.asm:21`). A bank byte makes
  the GOSUB frame 5 bytes; the frame marker's size field is 5 bits, so it fits.

**BUILT 2026-09-05 as `GP.BANKED <n>` / `GP.ENDBANKED`, and none of the three things this section
said had to be built were needed.** See `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/PLAN.md` for the whole account.

- **No bank-aware call opcode.** Offsets are 16 bit and wrapping, so every target is reachable; a
  branch with one end in the bank is corrected by ONE BYTE, because both bases are page aligned.
- **`BANK` keeps its semantics.** It is refused inside a region at compile time instead, and the
  library selects its own bank on the way in (below).
- **No companion file.** The region ships at the top of the p-code, page aligned, and the program's
  own bootstrap moves it into the bank before the runtime starts -- 33 bytes, which fitted in the
  padding at `$08DF..$08FF` after reclaiming 4 elsewhere. The workspace then starts where the region
  was, so it costs no low RAM at all.

What is left, and it is library work rather than compiler work:

- **A LOW MEMORY ENTRY SHIM PER PUBLIC ENTRY POINT.** A banked routine cannot select its own bank:
  by the time its first instruction is fetched the wrong bank is already selected. So each public
  name becomes a front door in low memory --

  ```
  GUI.OPEN:                    ' low memory -- the name the application calls
      BANK GUI.CODEBANK
      GOSUB GUI.OPEN.BODY      ' in the bank
      RETURN
  ```

  This is what makes the application's own banking a non-issue: it can `BANK`, `BLOAD`, `BSAVE` and
  `STASH` freely and never think about the code bank. MEASURED: one `BANK` is 5 bytes of p-code, so
  a shim is about 10 to 14 with the `GOSUB`, the `RETURN` and the line marker. At ~30 entry points
  that is ~400 bytes against ~7,500 moved out -- about 5%. `#DEFINE GUI.CODEBANK 5` feeds both
  `GP.BANKED` and the shims so the number cannot be written twice.
- **`STASH` must put the bank back.** The shim closes the way IN; this is the way OUT -- banked code
  calling a low routine that leaves a different bank selected, then returning into the bank. `STASH`
  is the only routine in `GPC-BASIC` that does it (`BMX` uses `POKE`). `BLOAD`/`BSAVE`/`BVERIFY`
  leave the bank where they stopped too, but they are called BY the application, on the way in,
  where the shim covers them.

WARNING: `GUI.OPEN` BANKS. It stashes the covered cells into `GUI.BANK` (`GUI.INC.BL:390`), so a
banked `GUI` is code in bank A switching to bank B and back on every call, and spends two banks
instead of one. A string literal is a bare pointer into the p-code (`pushstring.asm:21`).
Assignment concretes it onto the heap, so the ordinary paths are safe, but anything that holds the
pointer past a bank switch reads the wrong bank.

The size of the prize: `GUI` + `MENUVERT` + `LINEINPUT` is 3,973 bytes, one 8K bank with 4K spare.
For GPC-HELP that turns 2,458 bytes of workspace into about 6,400. The `MENUVERT` and `LINEINPUT`
trims listed above are worth ~1,300 for library work alone.

### Crunch AFTER BASLOAD, not before

`GPC-BASIC-TOOLS-SRC/cruncher` runs on `.BASL` source. Measured on `HELP.BASL` 2026-09-04, and the source-level
version is leaving most of it on the table:

| | BASIC lines | saved |
|---|---:|---:|
| uncrunched | 1,225 | — |
| CRUNCH `JOIN`, `KEEP` | 960 | 265 |
| CRUNCH `JOIN COLLAPSE`, `KEEP` | 943 | 282 |
| post-BASLOAD, GP blocks still breaking runs | **782** | **443** |
| post-BASLOAD, joining across everything legal | **579** | **646** |

A line is one byte of p-code plus four in the compiler's line table, and the object measurement
confirms it exactly: 1,225 → 960 lines, 10,474 → 10,209 bytes.

**It is NOT about shorter names, which was the first guess.** The join simulation at 250, 255, 500
and unlimited characters gives the identical 579 lines — no run ever reaches 250 bytes before
something else stops it. Of the 1,007 crunched source lines only **16** exceed 200 characters.
BASLOAD renaming `HELP.PAGE.LINES` to `HJ` buys nothing.

What actually stops the runs, biggest first:

- **Scope.** `ROOT` crunches `HELP.BASL` only, and the eight library modules are roughly 440 of the
  1,225 lines — untouched. After BASLOAD there are no modules, just one program.
- **`THEN`.** A line holding one may be joined *to*, never appended *to*.
- **133 branch targets.** After BASLOAD only lines actually branched to block a join; at source
  level all 68 labels do, plus every module label.
- **`GP.CASE` and the block keywords.** The engine breaks the run both ways on every `GP.` block
  keyword, which is the over-conservative guess its own notes flag as the tuning knob — and
  `GP.CASE 5 : body` is **documented as legal** (GP-BASIC.md §3.8: "More than one statement after
  the colon is fine"). That one alone is the gap between 782 and 579.
- Comments barely matter: `HOIST` over `KEEP` bought 17 lines of 265.

**What a post-BASLOAD tool takes on that the source one never faces**: labels are line numbers by
then, so every `GOTO`/`GOSUB`/`ON` target has to be rewritten as lines merge, and one wrong target
is a silent branch into the middle of a statement. That is the whole trade — 646 bytes for owning
line-number correctness.

Test material is in `source/drive/`: `HELPC.BASL` (JOIN/KEEP), `HELPH.BASL` (HOIST), `HELPX.BASL`
(JOIN+COLLAPSE), against `HELP.BASL`.

### RETURN in the editor was slow — FIXED, the table shift is GP.ASM now

Reported as "inserting a blank line scrolls slowly -- do ten and it takes a second or two", and it
was never the scrolling: **75% of a RETURN was the line-table shift**, 17% the full repaint.

**Old against new, in ONE program on ONE fixture** (`GPC-BASIC-TOOLS-SRC/editor/SLOTBEN.BASL` -- it carries a
verbatim copy of the pre-2026-09-02 loops, so the comparison owes nothing to two builds). 100 lines,
insert/delete at index 1, ten repetitions, real speed (`--nowarp`; TI is meaningless under warp):

| | old | new | |
|---|---:|---:|---:|
| `DOC.INSERT.SLOT` | **435** | **5** | 87x |
| `DOC.DELETE.SLOT` | **396** | **5** | 79x |

The old insert measures 435 against the 447 recorded when the problem was first found, which is the
harness agreeing with itself a day later. Ten RETURNs go from ~599 jiffies to ~160 -- a second down
to a quarter of one.

**How it is built.** BASIC works out WHICH BYTES MOVE and one of two `GP.ASM` blocks moves them.
The shift is +/- one entry so source and destination overlap, and **direction is the whole
correctness argument**: insert copies from the top down so it cannot eat its own source, delete from
the bottom up. Chunking preserves it -- insert takes chunks from the top, delete from the bottom.
The blocks patch their own operands (`STA MDS,X`) rather than holding pointers in zero page, which
is the idiom `EDITOR.BASL`'s two renderers already use and costs no assumption about where the
runtime keeps `zTemp0`.

**The segment boundary, which is the trap the old note warned about.** The table is banks 1..3 at
2048 entries, and one bank is selected for a whole copy, so the single entry whose destination is in
the NEXT bank cannot go through the block. Those go the old way, and there are at most two in any
shift. `GPC-BASIC-TOOLS-SRC/editor/SLOTTST.BASL` is the test: a 2,100-entry fixture, **every slot checked, not a
sample**, across twelve cases -- insert and delete at 5, 0, 2040, 2047, 2048 and the last index.
All twelve pass. A document under 2048 lines never crosses, which is exactly why a naive block
passes every casual test and then corrupts the first long file it meets.

**What it cost: 481 bytes** -- object 15,086 -> 15,567, `FREE` 6,400 -> 5,888. Unlike the renderers,
which came out SMALLER because the `FOR` loops they replaced were bigger than the assembly, this
one adds the segment-and-chunk arithmetic that did not exist before. There is still 1,792 bytes of
headroom (`FREE - 4096`). If it is ever wanted back, giving the blocks a 16-bit counter would delete
both BASIC chunk loops for maybe twenty bytes of assembly.

**THE REPAINT IS NOW THE DOMINANT COST**, which it was not before: `ED.RENDER.ALL` is ~102 jiffies
of the ~160 a RETURN now takes. An insert cannot dirty anything ABOVE the cursor row, so repainting
from `ED.CUR.ROW` down would roughly halve it and cost nothing near the bottom of a file. That is
the next move here, and only now is it worth making.

### `PROGRAM TOO BIG` was the compiler's own workspace, not the program — FIXED

**It was never the object buffer.** The message has THREE raise sites, not one, and only the last is
about the object: `STRMarkLine` (the line-number table), `CreateVariableRecord` (the variable name
list) and `_CAWriteByte` (`objPtr` reaching `ObjectCeiling`). The two tables shared ONE 8K bank at
`$A000-$BFFF` and grew towards each other, so the real limit was the SUM of the two -- and
`GPC-BASIC-TOOLS-SRC/editor` had quietly reached **7,981 of 8,192 bytes**, 97.4% of it:

| | | |
|---|---:|---:|
| line-number table | 1,461 entries x 4 | 5,844 |
| variable name list | 356 records x 6, + terminator | 2,137 |
| | **used** | **7,981** |
| | **left** | **211** |

Two hundred and eleven bytes is **fifty-two more lines of source**, which is why a page of filler
tipped it over while a third of the object budget sat unused. Reproduced before the fix at 120 extra
lines declaring no new variables: `PROGRAM TOO BIG @ 1647`.

**The fix is a bank each** (`x16_storage.inc`): the line table keeps bank 2, the variable list moves
to bank 4, and each bounds itself against its own window instead of against the other table. That is
**2,048 lines and 1,365 variables**, and neither can starve the other. `varstore_access` /
`varstore_release` are the second window pair; the split is clean because no routine touches both
tables -- `mark_line.asm` and `WriteMapFile` are the line table, `create.asm`, `findvar.asm` and
`reset.asm` are the variable list.

Verified: the 120-line build that used to fail now gives `OK CODE 16366 FREE 5120`, and the unpadded
editor compiles **byte for byte identical** to the pre-fix object (`OK CODE 15166 FREE 6144`,
`C.EDITOR.PRG` 28,223). All six compiler-runtime suites still pass -- they matter here because the
native test harness owns bank 1, and putting a table in that bank once broke `variables` and `arrays`
silently. `GPC.BIN` came out 13 bytes SMALLER; both bounds tests got simpler.

### THE REAL MAXIMUM PROGRAM SIZE IS 17,408 BYTES OF P-CODE, and 22,272 was wrong

Chasing the above turned up a number this file has been stating incorrectly. `ObjectCeiling -
FreeMemory` = 22,272 is where the compiler BUILDS the object; it is not what a program may be. At
write time `WriteObjectCode` computes

    newWorkspacePage = ObjectBase + pages(object) + FrameStackPages

and rejects anything leaving less than `MIN_WS_PAGES`. With `ObjectBase` `$3b00`, `FrameStackPages`
16 (4K) and `MIN_WS_PAGES` 16 (4K), everything from `$3b00` to `$9F00` -- 25,600 bytes -- is object
plus frame stack plus workspace, so the object may be at most **68 pages, 17,408 bytes**. That path
prints `PROGRAM TOO BIG` with **no `@ line`**, because the compile already finished.

Measured, not derived -- filler lines added to `GPC-BASIC-TOOLS-SRC/editor`, ten bytes of p-code each:

| filler lines | object | `FREE` | result |
|---:|---:|---:|---|
| 0 | 15,166 | 6,144 | OK |
| 120 | 16,366 | 5,120 | OK |
| **224** | **17,406** | **4,096** | **OK -- the last one that fits** |
| 585 | (21,016) | — | `PROGRAM TOO BIG`, no line: the write-time check |
| 600 | — | — | `PROGRAM TOO BIG @ 2186` -- entry 2,048, the line table |

**So `FREE` IS the headroom after all, once you know what it is headroom for.** It is the runtime
workspace, and a program is refused when it would fall below 4,096. The editor's `FREE 6144` means
**2,048 more bytes of p-code, about 200 more editor-shaped lines** -- and that, not the line table
and not 22,272, is the number to quote.

**Which limit now binds.** For editor-density code (10.4 bytes of p-code per line) the object wall
arrives at ~1,675 lines and the line table not until 12,286 code lines, so **the object budget binds
first, which is the correct outcome** -- the wall a program meets is now a real one about the program's
own size. Sparse code (many short lines) still meets the line table at 12,286 first. The line table is
six banks, 12,288 entries, two of them the compiler's own end lines.

**What could be done next, if the ceiling ever needs raising**, in increasing order of work: drop
`MIN_WS_PAGES` for a program that provably needs little workspace (it is a policy, not a hardware
limit), or the runtime-shrinking items above, since
every byte off the runtime is a byte `ObjectBase` moves down. None is urgent -- the editor has room
for another 200 lines and the honest number is now reported. The frame stack is already 2K
(`FrameStackPages = 8`), down from 4K.

### Save As accepts a BLANK name, and the editor then writes to nothing

Reported 2026-09-02. `ED.CMD.SAVEAS` (`GPC-BASIC-TOOLS-SRC/editor/EDITOR.BASL`) takes whatever `ED.PROMPT` hands
back and assigns it straight to `DOC.FILE.NAME$`:

    ED.PROMPT.MSG$ = "Save as: " : GOSUB ED.PROMPT
    IF ED.PROMPT.OK = 0 THEN GOSUB ED.REFRESH.FULL : RETURN
    DOC.FILE.NAME$ = ED.INPUT$

`ED.PROMPT.OK` only distinguishes RETURN from ESC -- **an empty field with RETURN is OK = 1**. So
`DOC.SAVEFILE` builds `"@:" + "" + ",S,W"` and opens `@:,S,W`. `ED.CMD.OPEN` has the identical hole
one routine above it.

**The fix is a length test, and it belongs beside the OK test** so both call sites get it:

    IF LEN(ED.INPUT$) = 0 THEN ED.MSG$ = "No name given" : GOSUB ED.ERR.MSG : GOSUB ED.REFRESH.FULL : RETURN

Worth trimming leading and trailing spaces too -- `LINEINPUT` returns the field as typed, and a name of
one space is as useless as none while looking like a real answer. `ED.CMD.SAVE` also routes to
`ED.CMD.SAVEAS` when the name is still `"UNTITLED"`, so this is the path a first save takes.

### The editor's SELF-CHECK runs out of runtime workspace — ROOT CAUSES FOUND AND FIXED

**Resolved 2026-09-02, and the diagnosis below was right about the leak and wrong about the leaker.**
Two independent bugs, both found by chasing the "unexplained" intermittency to ground:

1. **The runtime never reclaimed a string block.** `write_string.asm` set an "available for
   reclaim" flag on every block a string outgrew, and no code anywhere read it -- the heap only ever
   travelled down, so every growing string leaked its whole ladder of old blocks permanently.
   `StringConcrete` now scavenges: before lowering the ceiling it walks the heap (the blocks tile it
   exactly, `stringHighMemory` up to `storeEndHigh:00`) and resurrects the first dead block whose
   max length fits, ceiling untouched. FRE probes show the editor's render path reaching a fixed
   plateau instead of descending forever. Cost: the ~62 bytes crossed the page cushion below GPBase,
   so RT went 13,055 -> 13,311 -- **one page off every compiled program's max size.**

2. **The intermittency was never timing in OUR code -- it was a garbage read.** On a document-less
   boot `LINE.COUNT` is 0 and `ED.LOAD.LIVE` asked `DOC.LOAD` for line 0 anyway. Unguarded, that
   read a table slot never written, and the PEEK of wherever it pointed was taken as a LENGTH: the
   emulator randomises RAM, so boot built a 0..255-character garbage string -- a different heap
   every run. `DOC.LOAD` now returns "" for `LINE.INDEX >= LINE.COUNT`. With the guard in, the
   self-check went from 5-in-12 failing at random addresses to **12/12 clean, deterministic**, at
   FREE 5,120 -- less room than any row of the table below.

**CLOSED 2026-09-02, and the "next lever" guess above named the right suspect.** The
document-present self-check now runs to `M4 OK`, and every assertion the old build reached is
byte-identical -- the finds, `HWD MB= 70`, `GUI RESTORE 4378`. Document-less is identical to its
own green baseline too.

**The 579 bytes were the SEARCH, measured with `FRE` probes rather than guessed.** The descent
through the self-check was: entry 1,489 free, after loading `TEST.MD` **1,489** (the rebuilt
loader allocates nothing at all), after the FIND tests **910**. `ED.FIND.NEXT` folded the needle
AND EVERY LINE IT SCANNED into new strings -- `ED.FOLD.IN$`, `ED.FOLD.OUT$`, `ED.HAY$` -- then
walked each line with `MID$` per position, which allocates on every comparison. Three ~250 byte
blocks stayed owned for the rest of the run.

**Why "assign it back to empty" would not have helped, and this is the general lesson.** A Blitz
string variable OWNS its block and the capacity never shrinks; `A$ = ""` keeps the block and sets
the length to 0. The scavenger only reclaims a block a string OUTGREW, so a working buffer that
has once seen a 250-character line is spoken for until the program ends. **In this runtime the fix
for a big temporary is not to free it -- it is to never build it.**

`GP.INSTR` was there the whole time and takes a 1-based start of its own, so the search needed no
copy: the fold is `GP.ASM` in place through `GP.STRPTR` (`ED.UPPER`), and the scan is one
`GP.INSTR` per line. `ED.STRFIND` and `ED.FOLD` are gone. A find now costs **81 bytes, not 579**,
the editor is **16,057 bytes against 16,116** -- smaller as well as correct -- and `FREE` is back
to 5,120.

**The loader was rebuilt in the same pass** (`LINPUT#` plus one `GP.ASM` copy-and-translate),
which is why probe B costs nothing: **10.5x faster, 365 -> 35 jiffies for a 2,432 byte file**,
with `LOADBEN.BASL` timing old against new in one program. Two traps worth keeping:
`LINPUT#` on a channel whose `OPEN` found nothing returns `CHR$(0)` with `ST = 66` FOR EVER --
bit 1 is a read error, clean EOF is 64 -- and a `{VAR}` in a `GP.ASM` block needs a variable the
compiler has ALREADY made, so one first assigned further down the file is `UNKNOWN VARIABLE IN {}`.

**Method note, since it cost the day:** two rounds of plausible code changes bought 18 bytes; one
`FRE` probe run found the 579 in two minutes. Probe first.

The original diagnosis, kept because its numbers and its method lesson still stand:

### The original write-up — the leak was real, the "workspace" framing was half of it

Found 2026-09-02 while fixing the menu bar flicker below. The self-check fails with
`OUT OF MEMORY @ $0E53` about **one run in six**, on the same address every time, and **it has
nothing to do with whatever change happened to be in the build.** It tracks `FREE`:

| build | object | `FREE` | failures |
|---|---:|---:|---:|
| baseline | 15,567 | **5,888** | **0 / 24** |
| a new routine compiled but NEVER CALLED | 15,672 | 5,632 | 3 / 20 |
| the partial-repaint attempt | 15,672 | 5,632 | 4 / 24 |
| the menu bar guard that shipped | 15,647 | 5,632 | 3 / 20 |

**The never-called row is the control that settles it**: identical object size, zero behavioural
difference, same failure rate. Any change that grows the object by ~100 bytes pushes
`newWorkspacePage` up a page, takes 256 bytes off the runtime workspace, and the self-check --
which was already within 256 bytes of its limit -- starts failing. `$0E53` is `ED.CMD.SAVE`, which
builds strings, and `OUT OF MEMORY` is what `stralloc.asm` raises.

**The intermittency is the part still unexplained.** A deterministic program should fail
deterministically. The candidates are the two non-deterministic things in the run: `ED.CMD.SAVE`
writes a real file to the emulator's host filesystem, and the self-check drives its dialogs by
pushing keys into the KERNAL's keyboard buffer, which an interrupt services.

**What to do**: this is a TEST that fails for lack of memory rather than for a defect, which makes
every build sitting at `FREE 5632` look broken. Give the self-check room -- it holds several
document-sized strings alive at once and does not need to -- or accept it and run it twenty times.

**AND THE METHOD LESSON, which cost most of a session.** With a 1-in-6 fault, a three-run check is
worthless: three clean runs happen 58% of the time. I cleared the never-called control on three runs
and reported "same size, passes, so it is the logic" as a finding. It was noise, and the opposite of
the truth. Two more variants and a version with two extra `PRINT`s all "passed" the same way, four
clean results pointing four directions. **`scratchpad/flake.py` runs a binary N times and tallies,
stopping each run the moment the self-check declares itself; twenty runs cost about seven minutes.
Use it before believing anything in this area.**

### The menu bar repainted on every insert — FIXED

`ED.RENDER.ALL` opens with `GOSUB ED.RENDER.MENUBAR`, and that routine blanks the whole top row with
a full-width `ED.PUT.FIELD` before drawing the items back over it. Three passes over row 0, on every
RETURN and every BACKSPACE-join, and the blank pass is visible as a flicker.

**The bar now draws only when it would come out different.** The guard is inside
`ED.RENDER.MENUBAR`, so every caller gets it and no call site moved -- which matters, because the
first attempt at this restructured the refresh paths into an `ED.REFRESH.BELOW` and was much harder
to be sure of. An edit repaints the bar exactly ONCE, when the dirty star first appears, and never
again.

Three numeric tests cover everything the bar's appearance depends on: `ED.DOC.DIRTY` (the star),
`MENU.ACTIVE` (which item is highlighted) and `ED.MAP.TOP` (the hardware scroll moves the row it is
drawn at). The FILENAME is the fourth and it is a string, so it is handled by an `ED.MB.FORCE` flag
set at the three places the name changes -- **deliberately not by building a key string**, because a
string built per keystroke is an allocation per keystroke, and the entry above is what happens when
this program runs short of string space.

Cost: 80 bytes, object 15,567 -> 15,647.

**Still worth doing after this**: `ED.DO.ENTER` calls `ED.REFRESH.FULL`, which repaints every text
row, and an insert cannot dirty anything ABOVE the cursor. Repainting from `ED.CUR.ROW` down would
roughly halve the ~102 jiffies the repaint costs. Do it as its own change, and count the runs.

### A separate CRUNCHER utility for BASL source — and the C64 world is full of prior art

**BUILT 2026-09-03 as `GPC-BASIC-TOOLS-SRC/cruncher/`.** `CRUNCH.PRG` (front end) writes `CRUNCH.INPUT`,
chain-loads `CRUNCH.BIN` (engine); both GP.BASIC compiled by GPC, EMBEDDED so the sample stands
alone. **It is X16-NATIVE, not the host-side Python this note asked for** -- the two-program shape
was wanted instead, and the engine streams (`LINPUT#` in, `PRINT#` out) so a 62K source never
lands in RAM.

**The measurement held exactly.** `EDITOR.BASL` release: 449 joins and one `GP.IF` collapse,
**1,571 -> 1,316 BASIC lines and object 26,411 -> 26,189 -- 255 lines, 255 bytes, one for one**
(the object figure is the `KEEP` build; `HOIST` with REM-stripping reaches 26,156). Both tests
below pass: the flatten-and-diff gives 1,317 statements and 96 THEN clauses identical, and the
editor's `DEBUG.MODE = 1` self-check output is BYTE-IDENTICAL crunched against uncrunched.

Three things the note did not predict:

- **Trailing-REM stripping is OFF by default and asked for.** A REM on its own line is free, so
  only trailing ones cost anything, and cutting one throws the text away.
- **Comments breaking the join run costs almost nothing.** `KEEP` gets 449 joins to `HOIST`'s 481
  -- 32 lines -- and keeps every comment above the code it describes. The fear that 42% comment
  content would block most joins was wrong.
- **`COLLAPSE` is worth far less than it looks.** `GP.IF` block -> plain `IF` saves two lines, but
  `EDITOR.BASL` has exactly ONE `GP.IF`; the tree has 93 openers and 85 are in the cruncher
  itself. The 2 KB prize of dropping the GP block never fires, because every file using `GP.IF`
  also uses other GP keywords that pull it in anyway.

**Still to build**, and the engine refuses each by name rather than ignoring it: scope `TREE` and
`LIST`, output `INPLACE` (rename to `.BAK` first -- DOS `R0:new=old` is verified working on the
emulator's host filesystem) and `DIR`, the `LABELS` transform, the map file, and on-device
`VERIFY`. **`LABELS` cannot be per-file**: a label defined in `GUI.INC.BL` may be referenced only
from `EDITOR.BASL`, so the engine must walk the whole `#INCLUDE` tree for the reference set even
when it rewrites one file. That is what scope `TREE` is for.

Asked 2026-09-02, and it is worth doing because **a line costs exactly one byte of p-code.**
Measured, not guessed: hand-compacting `GPC-BASIC-TOOLS-SRC/editor/EDITOR.BASL` on 2026-09-02 joined **80**
lines and the object went **15,166 -> 15,086** -- 80 lines, 80 bytes, one for one. **A TRAILING
`REM` ON A CODE LINE COSTS P-CODE TOO**, where a REM-only line is free: dropping four of them from
`ED-MENUS.BASL` on 2026-09-03 took the object 13,127 -> 13,118, so call it ~2 bytes each. Both are
things a cruncher would take out for nothing. It also crossed a
page boundary, so `FREE` went 6,144 -> 6,400 and the program gained a whole page of workspace for
nothing.

**Most of what a classic C64 cruncher does, BASLOAD already does**, so do not rebuild it: BASLOAD
strips `REM`s and renames every variable to a two-character name (`A`, `A0`, ... `JP` in the
editor's `.SYM`) at tokenise time. Removing spaces buys nothing either -- they are gone in the
token stream. **Line joining is the one transform left that pays**, plus dead-label removal.

**The three rules it must not break**, all of which the hand pass had to respect:

1. **Everything after `THEN` is conditional.** Appending a statement to a line that ends in an `IF`
   silently makes it conditional. This is THE trap -- it compiles, it runs, and it is wrong only
   sometimes. A line ending in `IF ... THEN` can be joined *to*, never *appended to*.
2. **A label is a jump target.** In BASL a label names a line, so a line carrying one cannot be
   folded into its predecessor -- and `GP.CASE` bodies inside a `GP.SELECT` have the same shape.
3. **The line-length limit**, and BASLOAD's own limits on a source line.

**The verification that made the hand pass safe, and it should be the utility's self-test**:
flatten both files to a STATEMENT SEQUENCE (split on `:` outside string literals, drop comments and
blanks) and separately to the list of THEN CLAUSES, then diff both. Identical on both means no
statement moved and nothing changed conditionality. On the editor: 1,345 statements and 113 THEN
clauses, both sequences identical -- then a build, and the headless self-check (`DEBUG.MODE = 1`).
`scratchpad/flat.py` is the throwaway that did it and is worth keeping as the starting point.

**Prior art**: the C64 library has dozens of BASIC crunchers to read for edge cases before writing
one. They are worth mining for the traps rather than the algorithm, which is easy -- what they know
that we do not is which transforms bite.

**Keep it OUT of the compiler.** It is a source-to-source pass, it is host-side Python like
`deferscan.py` and `PRG2BASLOAD`, and it must be optional: crunched source is materially harder to
read, and this repo's own rule is that code should flow.

### Arrays into a bank — a lever on max program size

Asked 2026-09-06, out of the Paradoxon Basic question: the C64 trick of paging a ROM away to reach
the RAM underneath has no analogue here, because nothing is under `$C000`-`$FFFF` but more ROM. The
X16's answer is the `$A000` window, and the useful question is which of GPC's four data structures
should go through it. **Arrays are the one still in low RAM, and they are the best-shaped
candidate.**

**There is no array heap.** `DIM` bump-allocates upward from `availableMemory` in the same pot as
p-code, variables and the string heap, and `DIMWriteByte` compares against `stringHighMemory` on
every page boundary, so a too-big `DIM` raises `OUT OF MEMORY` and every element is charged directly
against the room the program has left to run in. An `%` element is 2 bytes, a float **6** —
`array.asm` multiplies the index by 3 and then by 2 — plus a 3-byte header per level.

**Arrays are bulk, indexed, and reached through one code path, which is exactly what a window
suits.** The menus were not: banking them netted **-29 bytes**, because a string value is a bare
pointer dereferenced at ~111 sites and banking helps strings you HOLD, not strings you USE. An array
element is fetched by arithmetic from a base, and the base is computed in one file.

**The seam is one idiom, and `grep variableStartPage source/runtime/source` finds every site — there
are twelve.** An array address is carried as a page-relative OFFSET, not an absolute address, and
turned into one with `adc variableStartPage` at the point of use. Arrays own four of the twelve
(`array.asm`) and the load/store owns two more — `indirect.asm`'s `rcall` and `wcall` macros, which
are every indirect read and write in the language.

**THE BANK BYTE ALREADY HAS A HOME, and this is the finding that makes it cheap.** `ArrayConvert`
writes the address back into the number-stack slot as `NSMantissa0/1` and then explicitly does `stz
NSMantissa2,x` / `stz NSMantissa3,x`. A bank number rides in `NSMantissa2` with **no change to the
stack entry, no new opcode and no ABI bump** — and bank 0 meaning low RAM is what that `stz` already
writes, so a program using no banked array pays nothing but the `rcall`/`wcall` test.

**Cost lands on the 1-D fast path**, which was worth ~31% and exists precisely because
single-subscript access is nearly all of them. Cost it there before anywhere else.

**First cut: one array per bank, no straddling.** 8,192 bytes is 4,096 `%` elements or 1,365 floats,
already far more than the workspace will ever give, and it keeps the index walk free of a carry into
a bank register. A straddling array is a second increment, if anything ever wants one.

**Open, and to be settled before any code:**

- **How the bank is named.** Explicit, like `GP.BANKED`, not automatic — `DIM A%(1000) BANK 9` or a
  `GP.` statement beside the `DIM`. Automatic placement needs an allocator nobody has written, and
  there is no compatibility to keep, so the explicit form costs nothing to change later.
- **String arrays move the pointers, not the text.** Elements are heap pointers into low RAM, so
  banking one saves 2 bytes an element and moves nothing that matters. Say so in the docs or someone
  will bank the wrong array.
- **`BANK` inside an expression.** A banked array reference selects a bank mid-expression, so
  anything holding a pointer across it reads the wrong bank — the `ED.ALTKEYS` trap again. The
  `rcall`/`wcall` pair is the only place that can put the caller's bank back, and it must.
- **MEASURE FIRST.** Nothing measures how much workspace a real program's arrays take; the editor's
  `FREE 6144` is the whole two-ended heap and says nothing about the split. Paint the workspace the
  way the frame-stack entry above proposes painting the gap, and get the number before designing to
  it.

Prior art, all in this tree: p-code executes from a bank (`docs/memory/pcode-runs-from-a-bank-proven.md`),
`GP.BANKED` moves a p-code region into one, and the compiler's own line table and variable list have
a bank each. The lesson from the menus is the one to carry in: **banking wins on bulk, not on count.**

### The MENU string arrays live in banked RAM — DONE, and it broke even

Asked 2026-09-02, built 2026-09-03. `ED-MENUS.BASL` (`#INCLUDE`d beside `ED-STORE.BASL`, which was
`STORE.BASL` until the same commit) owns the whole menu layer now -- `ED.MENU.SETUP`,
`ED.MENU.BAR.ITEMS`, `ED.DRAW.DROPDOWN` -- and keeps the title, item and accelerator text in
**bank 5** at a fixed 32-byte stride: `[len][chars]`, slot N at `$A000 + N * 32`. No allocator and
no pointer table, deliberately -- `ED-STORE.BASL` already demonstrates that shape, and a small
fixed set of strings does not need it.

**MEASURED, AND IT IS A WASH.** `FRE(0)` either side of `ED.MENU.SETUP`, release build:

| | before | after | |
| --- | --- | --- | --- |
| low RAM taken by menu setup | 473 | 224 | **saved 249** |
| p-code (probe pair) | 12,910 | 13,155 | **cost 245** |
| free at that point | 5,449 | 5,420 | **net -29** |

The shipped release is 12,882 -> **13,118**, +236, after the comments were cut back. The 14 strings
really were 249 bytes of low memory and really are gone; `EDMNU.PUT`, `EDMNU.GET` and the setup
lines cost almost exactly the same again. **The estimate this entry used to carry --
"order 1 KB" -- was wrong by 4x**, because only 14 of the 42 DIMmed slots were ever populated and
every one of them is short.

**THE RULE THAT CAME OUT OF IT, and it is the one to apply before banking anything else: the win
scales with string LENGTH, not with count.** A block is `max(10, len * 1.5) + 3`, so a 4-character
menu item costs 13 bytes and nets about 6 when moved, while a 30-character one costs 48 and nets
about 41. Menu items are short, which is why this example only breaks even. Point the same 40 lines
at help text, templates, a file list -- anything long and held -- and it pays from the first few
strings.

**Three findings worth keeping:**

- **BASLOAD resolves a hyphenated `#INCLUDE`.** No source filename in the tree had a hyphen before
  `ED-STORE.BASL` / `ED-MENUS.BASL`, so this was an open risk on the rename. It works.
- **`MENUVERT.ITEM$` cannot move**, and is the low-RAM staging array the fetch loads into. The
  library reads it directly, and a string value is a bare pointer with no bank byte in it.
- **`ED.ALTKEYS` has bank 0 selected for the KERNAL keymap** while it scans, so the three
  initial-scans stopped reading `MENU.NAME$` and read `MENU.HOT$` instead. That **also fixed a
  latent bug**: an accelerator does not have to be the title's initial, and where it is not, ALT
  was bound to the wrong letter.

Verified: release `OK CODE 13127 FREE 7936`; CORE `M4 OK`; OPTIONAL `M4 OK`, with the dropdown
fetching all five File items out of the bank in order (`DDROWS 192 78 79 83 83 69 192`).

### EDITOR.BASL wants three more files split out of it

Asked 2026-09-03, one of four done. `ED-MENUS.BASL` now owns the menu layer end to end (data,
drawing, keys and dispatch) and `ED-STORE.BASL` has always owned the document store, which leaves
`EDITOR.BASL` at **1,415 lines** -- 1,476 until the prose was cut back on 2026-09-03, which took
62 lines and not one byte, every `REM`-only line being free. The blocks still in it, biggest first:

| block | lines | code | what it is |
| --- | --- | --- | --- |
| the self-check | 394 | 243 | `ED.SELFCHECK` .. `ED.GUI.SUM` |
| view / render | 330 | 135 | `ED.REFRESH.FULL` .. `ED.PUT.FIELD` |
| commands + prompts | 166 | 118 | `ED.CMD.*`, `ED.PROMPT`, the message helpers |

- **`ED-TEST.BASL` is the biggest and the easiest**: 24% of the file, and the only block that is not
  the product. Zero p-code either way, since release already compiles it out. **The guards must stay
  FLAT inside the included file** — wrapping the `#INCLUDE` in `#IFNDEF ED.RELEASE` puts the two
  half-guards inside it, and BASLOAD does not nest `#IFNDEF`: it gives `ENDIF WITHOUT IF` and a
  6-byte PRG that then "compiles" to `OK CODE 11`, which reads like a compiler result and is not.
- **`ED-CMDS.BASL` pairs with an open bug** — "Save As accepts a BLANK name" above is in
  `ED.CMD.SAVEAS`, so the split and the fix are one pass.
- **`ED-VIEW.BASL` is the most delicate**: it holds both `GP.ASM` renderers, and `{VAR}` needs the
  variable slot to already exist, so anything it reads must still be assigned textually earlier.

### A LISTBOX, single and multi select — DONE 2026-09-03, as `GUI2.INC.BL`

**The API is `GUI.LISTBOX.*`, in a file called `GUI2.INC.BL`.** It reads as the GUI dialog it is --
`GOSUB GUI.LISTBOX` beside `GUI.YN`, `GUI.MENU`, `GUI.TEXT` -- while the #INCLUDE is what you leave
out when you do not want it. Its own file, not a fourth entry point in `GUI.INC.BL`: a scrolling window and a set of marks are
wanted by nothing else in the library, so `#INCLUDE "GUI2.INC.BL"` when you want a listbox and pay
nothing when you do not. It builds on `GUI.OPEN` / `GUI.CLOSE` rather than a copy of them, and
draws through `MENUVERT.ROW`, which is what the old entry said to do.

**The two open questions, answered:**

1. **The window is `MENUVERT.SCROLL`**, a new input on `MENUVERT.INC.BL`: screen row R draws
   `ITEM$(SCROLL + R)`. **It is an OFFSET defaulting to 0, not a 1-based top-row number**, and that
   is the whole safety of it — an unassigned variable is already 0, so the editor's bar, its
   dropdown and `GUI.MENU` are unchanged without touching any of them. A 1-based input would have
   read `ITEM$(R-1)` everywhere it was left unset. `MENUVERT.RUN` does not touch SCROLL, because
   scrolling needs a key loop that knows the list is longer than COUNT — which is `GUI.LISTBOX`.
2. **The marks are a string**, `GUI.LISTBOX.MARKS$`, one character an item. No second array to DIM and no
   bound to guess, and **`GP.STRPTR` lets SPACE POKE one byte rather than rebuilding the string**,
   so toggling allocates nothing where `LEFT$ + CHR$ + MID$` would leave a dead block per keypress.
   The price is 250 items, which is a string.

**Also decided:** one entry point with `GUI.LISTBOX.MULTI` rather than two labels; no wrap at either end,
because a list you page through is one you can be lost in; and the bottom frame edge says nothing it
does not have to -- `2 SELECTED OF 20` in multi, following every SPACE; `20 ITEMS` for a single
list too long to see at once; blank for one that fits. It was the window position, `11-20 OF 47`,
until it was pointed out that what you want to know is how many you have picked, not which slice
of the list you are looking at. Digits and capitals only either way, so no glyph indices are
needed from a caller with a re-ordered font. **The mark column belongs to `GUI2`, not `MENUVERT`** — the rows are
indented and MENUVERT owns only the text columns, so the caller's array is never edited to carry a
marker.

**It answers OK or CANCEL the way the rest of the family does.** A dimmed row under the list reading
`ENTER = OK    ESC = CANCEL`, with the two key names lit -- `GUI.TEXT`'s hint, its words and its two
offsets, because a dialog should say this the same way wherever you meet it. Fixed text, not
`GUI.HINT$`: the names are lit at known offsets rather than searched for, which is the trade
`GUI.TEXT` makes and `GUI.YN` does not. It costs the body a spacer row and a hint row, the box a
minimum width of 26, and the screen cut goes from `ROWS - 6` to `ROWS - 8`.

**`GUI2TST.EXP.BL` is the regression**, on the `kbdbuf_put` harness `MENUTST.EXP.BL` uses. 14 cases,
green first run: paging, HOME/END, both no-wrap ends, ESC, marks surviving a scroll, a marks string
of the wrong length being replaced rather than indexed past, a one-item list and an empty one. A
fifteenth measures the box off a one-item call -- 9 rows and a 26 wide body -- which is how the hint
rows are checked without reading VRAM.

**Two BASLOAD facts this cost, both now in memory:**

- **`#DEFINE` and `#IFNDEF` reject a DIGIT in the symbol name** — `INVALID PARAMETER`, and the
  6-byte PRG that "compiles" to `OK CODE 11`. Variables and labels take digits happily, and
  BASLOAD's own manual says identifiers may contain them. **So `GUI2.INC.BL` has no `#DEFINE`s and
  no include guard at all**: a `GUI2.*` constant cannot exist, and a second name space for one
  module is worse than a number written where it is used. The numbers are compile-time text either
  way, so this costs nothing — `OK CODE 6199` before and after.
- **An `#INCLUDE` is never optional.** BASLOAD resolves every label in the file, not the ones a path
  reaches, so `GUI.INC.BL` needs `MENUVERT.INC.BL` **and** `LINEINPUT.INC.BL` present even in a
  program that only calls `GUI.YN`. Its header said "GUI.MENU only" / "GUI.TEXT only"; that is true
  of the calls and false of the build, and is corrected.

### The editor has LINE NUMBERS down the left — DONE

Shipped 2026-09-02: four digit columns and two blanks, right aligned, `THEME.DIMMED`, blank past
the end of the document. On **layer 0**, because it scrolls with the text. Digits are VPOKEd, not
`STR$`-ed -- a string per row on the scroll path is an allocation per row, and blocks do not come
back. `ED.GUT.W` is added by exactly two places, the row renderer and the caret; the horizontal
scroll follows for free because it already works in `ED.TEXT.WIDTH`.

**THE TEXT COLUMN MUST BE EVEN, and this is the finding worth keeping.** `ED.ROW.STREAM` writes two
cells at a time through VERA's **FX cache, and that write is 4-BYTE ALIGNED** -- it lands at
`address AND NOT 3`. A 5-column gutter put the text base at byte 10, which rounded down to byte 8:
the document rendered one column left and ate the gutter's last cell, and the only reason this had
never bitten is that column 0 is aligned. Anything else that ever wants an odd column out of that
block -- `ED.PUT.FIELD` included -- has the same trap waiting.

Cost 298 bytes, which is one page of workspace (16,057 -> 16,355, `FREE` 5,120 -> 4,864). **The page
is recoverable**: fold the gutter into `ED.ROW.STREAM`, which already has VERA pointed at the row,
instead of a separate routine full of VPOKEs.

### Comment density — DONE, editor, library and examples

**The rule, in the user's words:** *"code needs to be written so it flows and the programmer can
follow it. When there are lots of REMs it might look good to an employer counting lines, but to me
it means the code is not flowing, the vars are not named right. Go lighter on the REMs, keep adding
them but more concise, just a note or two."*

**What that means in practice**, from the three files done so far:

- **Keep** what the code cannot say: a hardware fact (`$0372` bit 6 and why it is poked and not
  `CHR$(15)`'d), an ordering constraint (two font copies where one reads what the other writes;
  first-match-wins in a hint line), a trap (`GP.DO 0` loops forever; a block's test is at the
  bottom, so a width of 0 writes one cell).
- **Keep** the interface. A library module's parameter table and per-routine in/out block are what
  a caller opens the file to read, and they are not what the complaint was about — `GUI.INC.BL`
  cut only 31% for that reason, against the editor's 40%.
- **Cut** the paragraph that narrates the line beneath it, the eulogy for a routine that was
  deleted, and the argument for a decision already made and already visible in the code.

**A comment left too long is usually also a comment left WRONG.** Every file done so far had stale
blocks, and the length is what hid them: `EDITOR.BASL` still explained the `+64` glyph bias in three
places after `GUI.FRAME` removed it (one of them in the self-check, giving a stale reason for a
correct expectation), and carried a note saying the dropdown's frame was `GP.BOX` style 0 with
another forty lines on saying it was eight `GP.FILL`s — it is neither. `GUI.INC.BL` still documented
`GUI.GLYPH`'s six as `GP.FILL` arguments needing the 64 bias. **Read for staleness while trimming;
that is where the value is, not in the line count.**

**Method that made this safe**, and worth reusing: do it as a script of exact comment-block
replacements rather than a rewrite, then prove the code did not move —

    grep -v -E '^[[:space:]]*(##|REM([[:space:]]|$))' <old> vs <new>   # must be identical
    ... then rebuild and check the object is byte-identical

Both editor rebuilds landed on `OK CODE 15166 FREE 6144 RT 13055`, `EDITOR.PRG` 26,899 bytes, so the
trims are provably free. Watch two things: `BENCHROWS.BASL`'s `REM`s are the **GP.ASM source itself**
(under `#REM 1`) and must not be touched, and `GUI.INC.BL` has **two copies** — `GPC-BASIC/` and
`GPC-BASIC-TOOLS-SRC/editor/GPC-BASIC/` — that have to stay identical.

**DONE, all of it.** `GPC-BASIC-TOOLS-SRC/editor/EDITOR.BASL` 709 -> 423 prose lines, `STORE.BASL`, and all
thirteen `GPC-BASIC/*.INC.BL`: **2,195 -> 1,753 prose lines**, code verified identical file by file
and the editor rebuilding to the same `OK CODE 15166 FREE 6144 RT 13055` with `EDITOR.PRG` the same
26,899 bytes. `BENCHROWS.BASL` inspected and correctly left alone -- its `REM`s are GP.ASM source.

Per file, prose lines before -> after: `GPB` 376 -> 286, `GUI` 372 -> 256, `MENUVERT` 248 -> 173,
`BMX` 248 -> 194, `SORT` 174 -> 134, `MENUBAR` 164 -> 131, `STASH` 158 -> 123, `STRINGS` 147 -> 118,
`LINEINPUT` 142 -> 109, `STRCASE` 101 -> 80, `APPSYS` 71 -> 59, `STASHFILE` 56 -> 45, `THEME` 54 -> 45.

**A LIBRARY CUTS LESS THAN A SAMPLE, and that is right rather than a shortfall.** The editor lost
40%; the modules lost 20-30%, because a module's parameter table and per-routine in/out blocks are
what a caller opens the file to read. `GPB.INC.BL` is the extreme -- 286 prose lines against 33 of
code -- and that is a keyword reference doing its job. What came out of it was the same "X is gone,
it was N bytes of the all-or-nothing block" lecture written four times over, for `GP.SORT`,
`GP.STASH`, `GP.MENU` and the string statements.

**IT CAME BACK IN `STRINGS` AND `STRCASE`, 2026-09-07, and was cut again.** Writing the trims,
`STR.SPLICE` and the new headers took `STRINGS.INC.BL` to 371 lines and `STRCASE.INC.BL` to 149 --
past where either started. Re-cut to **275 and 102**, prose 138 and 42, with `STRCASE` back to half
its post-sweep 80. What went in was exactly what rule 5 forbids: the same "BASIC, not ASM, and it
has to be" argument written three times, the history of what the routine used to be, and the
byte-count arithmetic behind a decision already made. Both rebuilt to the same object -- `STRCTST`
`OK CODE 825`, `STRTST` 33/33 -- and `GPBMODS` tokenised 38,226 -> 37,197 for it.

**AND THE EXAMPLES**, 948 -> 847 prose lines across 21 `.EXP.BL` files. A smaller cut than the
library's, and honestly so: most were already under one comment line per line of code, because an
example's comments largely ARE the example. The work was concentrated in `SORT` 137 -> 102,
`ASM` 98 -> 72, `STRINGS` 87 -> 74, `SCREEN` 78 -> 66, `ARRAYS` 57 -> 49 and `MENU` 46 -> 39, and
what came out of them was the same "X was a keyword and is not any more" paragraph the library
carried, plus a `#REM 1` explanation that already lives in `GPB.INC.BL`.

**Two stale lines found and fixed in `SCREEN.EXP.BL`**, which is the real return on the pass: it
still advertised "one of SIX styles" and listed the old numbering -- `0 solid 1 dither 2 single line
3 rounded 4 thick 5 thick shaded` -- after styles 1 and 5 were deleted on 2026-09-01 and the rest
renumbered. **The demo loop below it already said `FOR STYLE.N = 0 TO 3`**, so the code had been
fixed and the comment had not. A sweep of every example for retired keywords and stale style numbers
found nothing else: the remaining `GP.SORT` / `GP.UPPER` / `GP.MENU` mentions are all correctly
phrased as history.

**The whole item is now DONE** -- editor, library and examples.

### Name the output after the source — DONE, but by the caller

The ask was for Blitz to derive the output name from the input, so that compiling `DIR.PRG` produced
`C.DIR.PRG`. It does better than that now: **it takes both names from `GPC.INPUT`**, a three-line
control file (source, object, options — options are read but ignored). So the caller says what the
output is called, and `C.DIR.PRG` is just what you happen to type. Compiling several programs into
one directory no longer clobbers anything, and the compiled and interpreted versions of a program
can sit side by side on the disk.

There is **no fallback**: without a readable `GPC.INPUT` the compiler prints `NO GPC.INPUT FILE` and
stops. A compiler that guesses at what it was asked to build is worse than one that refuses. Every
caller in the tree — `source/application/Makefile`, `bench/run-bench.sh`, the reproductions under
`fixes/` — therefore writes one.

`GPC.PRG` (`source/gpc/GPC.BASL`, BASLOAD source) is the front end: it asks for the two names, writes
the file, and hands the machine over to the compiler.

### Two more themes, `x16` and `grey` — TODO

`GPC-BASIC/THEME.INC.BL` ships three palettes, selected by `THEME.ID` (0 classic, 1 dark, 2 light),
with `THEME.NEXT` to cycle them. `GPB.HELP` binds that to **T**. Wanted: two more.

- **`x16`** — the machine's own look, the pair the KERNAL sets at power-on. **Read it out of `$0376`
  on a freshly booted R49 rather than typing what it looks like** — the candidates are `$61` (white
  on blue) and `$6E` (light blue on blue), and this file's whole point is that the second-hand answer
  is the one that turns out to be wrong. Note the existing *light* palette is **already blue-backed**
  (`6*16+6` page, `6*16+1` text), so `x16` is less a new look than the exact one; decide at that
  point whether `light` should stop being blue.
- **`grey`** — modelled on **XFMGR**'s panels: a grey page with the border and dimmed roles picked
  out of 11/12/15 (dk/md/lt grey). Take the numbers off XFMGR itself, not off a memory of it.

Two things fall out of it:

- **~~`THEME.DARK` stops being the right interface.~~ DONE.** It is `THEME.ID` and dispatches on
  the number. 0 stayed the blue palette rather than becoming `light`, so no existing program changed
  appearance; `light` is 2, and `x16` and `grey` take 3 and 4.
- **Each palette is p-code in every program that includes the module**, used or not — seven straight
  assignments plus a branch, and dead code is not free here (see the module-level elimination item
  under *A MASTER COMPILER* below). Four palettes roughly doubles `THEME`'s 45 lines. If that reads
  as too much, the alternative is one indexed table rather than four branches of assignments.

### The end-of-compile report wants more than three numbers — DONE 2026-09-14

Built in `memreport.asm`. The report is a short block, one item a line: `LOW CODE`, `LOW FREE` with the
frame stack beside it, the runtime, `LINES`, `DEAD CODE`, a `BANK` line for each bank, and
`TOTAL BANKS`. `GP-BASIC.md` §7 shows it. The request below is kept as written; only the removed-lines
bullet is still open.

`source/application/source/compiler/memreport.asm` prints one line after OK:

    CODE 1234 FREE 20480 RT 12031 GP-BASIC OUT

That is the p-code size, what is left above it, and the embedded runtime — the three numbers that
existed when `PROGRAM TOO BIG` was the only feedback anyone got. It is no longer the whole picture.
A program that banks has most of its cost somewhere the line does not mention at all, and nothing
reports how big the source was.

Wanted, at minimum:

- **Lines compiled.** The one number every other compiler prints and this one does not. It is also
  the number that makes the rest divide into something meaningful — bytes of p-code per line.
- **Banks used, and bytes used in each.** `GP.BANKED` regions and `GP.BANKEDSTR` groups both consume
  8K banks, and today the only way to see what they cost is the map file. `nextRegion` and
  `gpBankStart` already hold what is needed; the string groups are resolved at compile time, so
  their sizes are known too. Per-bank, not just a total: a bank that is 90% full is the thing worth
  knowing before the next `#INCLUDE` goes in.
- **Memory in one shape rather than three.** `CODE` and `FREE` are already there and `RT` is
  conditional; a program with regions has a fourth number and there is nowhere to put it. Decide
  whether the report stays one line and grows, or becomes a short block. A block is the honest
  answer once banks are in it, and the compiler is not printing this in a loop.
- **Dead code on its own line, in words — DONE.** It was two bare numbers on the end of the line,
  `... RT SHARED RT DEAD 74 646`, and nothing said the first was lines and the second bytes. It now
  prints on a new line:

      DEAD CODE:   74 LINES REMOVED,  646 BYTES SAVED

  Still only when `GPC.INPUT` line 5 turned the option on. The numbers are `dcListCount` and pass
  zero's length less pass one's, as now.
- **Show which lines were removed, as source file and line — host tool, not started.** The D file
  holds tokenised line numbers only, and a big `.SRC.PRG` cannot be LISTed. No de-tokenised file
  and no asm are needed: every label in the `.SRC.SYM` has its source file, source line and BASIC
  line, so a script can take the nearest label above a D number and count forward through the
  `.BASL` or `.INC.BL`. That gives the original text, long names kept. A prototype
  (`dclines.py`) was tried on GPB.HELP: 176 of 185 label pairs agreed, and the 9 exceptions were
  labels on the last line of an include, which the self-test counts wrongly. Plan: add it to the
  repo, run it from `build_basl.py` / `compile_shared.py` after a dead-code build, and group the
  output by routine (`LINEINPUT.ASK  LINEINPUT.INC.BL 164-169  6 lines`). A stale `.SYM` shifts the
  lines; the self-test catches that. Prog8 has no such util.

`LOW FREE` excludes the 2K frame stack, and the report prints the frame stack beside it. See [Blitz runtime slack and limits](docs/memory/gpc-blitz-runtime-slack-and-limits.md)
for what the ceilings actually are, and the standing rule that a build-side cap is a bug, not a spec.

### The report never says how much of the variable arena is gone — OPEN, added 2026-09-23

The banner prints `LOW CODE`, `LOW FREE`, `FRAME STACK`, `LINES`, `DEAD CODE` and a `BANK` line for
each bank. It does not print the budget that stops a growing program first: the 4,096 bytes of
scalar variables a p-code operand can address, `MaxVariableSpace` in
`source/compiler/source/storage/create.asm`. Going over it raises `TOO MANY VARIABLES @ <line>` in
PASS 1, and until that happens nothing tells anyone how close they were. An untyped scalar spends 6
bytes of it, a `%` or a `$` spends 2, and an array's head slot spends 2 whatever its elements are --
so the arena is a count of names, and it is a different budget from `LOW FREE`.

The figure is already computed and already trusted at the moment the report prints. Pass one leaves
it in `freeVariableMemory`; `source/compiler/source/main/compiler.asm` copies it into
`pass1VarSpace` before `STRReset` zeroes the original, and pass two recomputes it and diverges to
`_SCEDiverged` if the two disagree. One more line in `PrintMemoryReport`:

    VARS 3402 OF 4096

The cost is bytes of compiler, not bytes of the compiled program.

The editor sample measured 3,968 of the 4,096 on 23rd September 2026 -- 128 bytes of headroom, about
twenty more untyped names -- and typing its own 148 scalars `%` the same day brought it to 3,378,
then to 3,402 once six of those names went back to untyped because they hold addresses. The
only way to see either figure today is a host-side script that counts the names in the `.SYM`
(`source/gpc/int16scan.py`), which is no use at all to someone compiling on an X16, and that is the
whole argument for the line.

Needs a compiler rebuild afterwards: `make libraries` alone leaves the shared runtimes stale and
fakes a test failure.

### `BASLOAD-GPC` wants the same report — BEFORE RELEASE, once it is done

The new BASLOAD in `BASLOAD-GPC/` is the `.BASL` → `.PRG` step, and when it lands it needs the same
end-of-run treatment as the compiler above: **lines processed**, the size of what it wrote, and what
memory it had to work in. Today's BASLOAD says almost nothing, and its failures are quiet — a
truncated output looks exactly like a successful one, which is why the streaming fork carries an
explicit SUCCESS check (see [BASLOAD streams to a file](docs/memory/basload-streams-to-a-file.md)).
A line count and a byte count at the end are the cheapest version of that check the user can see for
themselves.

Not a duplicate of the compiler's report — different tool, different numbers — but it should read
like the same program printed it. Settle the compiler's shape first, then follow it.

### The help does not know about dead-code elimination — DONE

**DONE 2026-09-14, in e9d11cf.** `GP-BASIC.FILES.md` says `GPC.INPUT` is up to five lines, and
`GP-BASIC.md` §7 has `### Removing dead code` and the `DEAD CODE` banner line. Every reason below now
reads "unless the compile removes dead code" or is gone, in the root library and the working copy
alike; `MENUBAR.BANK.INC.BL` went with the twins. The `GPC-HELP` copies and `.HLP` pages are patched
from the render delta and no longer list the `GP.FN` aliasing bug. The sample-local copies under
`GPC-BASIC-TOOLS-SRC/editor/GPC-BASIC/` and `GPC-BASIC-TOOLS-SRC/XBASE/GPC-BASIC/` took the same wording the same day.

Added 2026-09-13. GPC V1.1 removes unreached lines when `GPC.INPUT` line 5 names a removed-line file, and the banner
then prints `DEAD CODE: N LINES REMOVED, B BYTES SAVED`. The help sources in `GPC-BASIC/`, which build
GPB.HELP and the `GPC-BASIC-TOOLS-SRC/GPC-HELP/GPC-HELP*.md` copies, say neither.

- `GP-BASIC.FILES.md:44` says `GPC.INPUT` is "up to four text lines". It is five: document line 5,
  what the removed-line file holds, and the banner line.
- "BASL has no dead code elimination" is given as the reason for a module split or a warning in
  `GP-BASIC.FILES.md:148`, `GP-BASIC.md:477`, `:491` and `:2154`, `GP-BASIC.GLOBALS.md:364`,
  `README.md:97`, and the banner headers of `STASH.INC.BL`, `STASHFILE.INC.BL`, `MENUBAR.INC.BL` and
  `MENUBAR.BANK.INC.BL`. Each is now true only with the option off. Check each against what the option
  removes, and reword rather than delete where the split still pays for a build without it.
- Banner headers are edited in the library working copy first, then copied to the root.
- Regenerate the help once the sources are done. The generated copies also still list the `GP.FN`
  string aliasing bug, fixed 2026-09-13.

### The example BASLOAD files want the same review as the help — added 2026-09-14

The help is being brought in line with GPC V1.1, the `GP.FN` fix and `.bgosub`. The example programs
are documentation too, and nothing has checked them against those changes. The set is the 26
`.EXP.BL` files in `GPC-BASIC/` and `GPC-BASIC-TOOLS-SRC/GPB-MODS-TESTING/GPC-BASIC/`, and the `.BASL` programs
under `GPC-BASIC-TOOLS-SRC/`: editor 7, XBASE 4, GPB-MODS-TESTING 4, cruncher 3, GPC-HELP 1, color-test 1.

Check each for:

- A `BANK` statement, a shim or a `.BANK.INC.BL` twin used to call into a `GP.BANKED` region. A call
  from outside a region now selects its bank itself, and the twins and shims are deleted.
- `ON n GOSUB` into a region, or a `GOTO` from one region into another. Both are refused with
  `NOT IMPLEMENTED`.
- A copy of a `GP.FN` string result taken to dodge the aliasing bug. It is no longer needed.
- "BASL has no dead code elimination" given as a reason. It is true only with the option off.
- `FNT(1)` written for `FN T(1)`. BASLOAD tokenises it as the array `FNT`, and the compile succeeds.

Found so far, by grep:

- `GPC-BASIC-TOOLS-SRC/XBASE/XBASE.BASL` lines 26 to 136 include `SHIM.*` files and `X.BANK.INC.BL` twins from
  its own `GPC-BASIC/` copies, and lines 235 to 259 claim bank numbers by shim name.
  `XBASE.GUI.TEST.BASL:84` and `:139` name `SHIM.GUIBANK`. XBASE is to be dropped, so decide that
  first.
- `GPC-BASIC-TOOLS-SRC/GPC-HELP/GPC-BASIC/` names banked twins in `COMBO.INC.BL:54` and `:181`, `GUI.INC.BL:100`,
  `LINEINPUT.INC.BL:66`, `MENUVERT.INC.BL:70` and `THEME.INC.BL:34`.
- `FORM`, `GUI`, `GUI2TST`, `MENU`, `MENUDEMO` and `MENUTST.EXP.BL` each hold a `BANK` or
  `GP.BANKED` line. Check whether each is still needed.

A review reads the text. Whether each example still tokenises and compiles is
`### NOTHING BUILDS THE EXAMPLES` under `## Build / infrastructure`.

### The help has no section on compile error messages — TODO, added 2026-09-14

The help names a message only where the feature that raises it is described: `GP.BANKEDSTR NEEDS
SHARED` and `NOT IMPLEMENTED` in §3.10 and §3.12, `OUT OF MEMORY` in §7. Nothing lists them. A
message on the compile screen has no place to be looked up. Add a subsection to §7 of
`GPC-BASIC/GP-BASIC.md`, "Memory, and what the compiler tells you", that gives each message, what
raises it and what to change, then carry it into `GPB.HELP` and the
`GPC-BASIC-TOOLS-SRC/GPC-HELP/` copy. The `.HLP` files carry hand edits, so patch the render delta rather than
re-running `MKHELP.PY` plain.

There are three sets.

- **BASLOAD's 19 messages**, in `BASLOAD-GPC/src/response.inc`. They arrive before GPC runs, and
  `ERROR: INVALID PARAMETER` or `DUPLICATE SYMBOL` reads as if the compiler raised it. A message ending
  in `IN` is followed by the file name and the line of that file, not a BASIC line number. Nothing in
  `BASLOAD-GPC/src` raises `BASIC RAM FULL` any more. Two causes a user will not guess are in the
  memory notes: `#DEFINE` rejects a name holding a digit (`INVALID PARAMETER`), and a label and a
  variable with the same name collide, `$` or not (`DUPLICATE SYMBOL`).
- **The 19 shared messages**, listed in `source/common-scripts/errors.py`. The compiler and the
  runtime print the same text, so the section has to say what each means at compile time, and which
  of them a compile never raises. `SYNTAX ERROR`, `TYPE MISMATCH`, `BLOCK MISMATCH`,
  `UNKNOWN LINE NUMBER` and `PROGRAM TOO BIG` are the ones a user meets most.
- **The compiler's own messages**, `.text` strings in `source/compiler/source/commands/` and
  `source/application/source/compiler/`:
  - `gpdefproc.asm` — ten, from `GP.DEFPROC VERB IS NOT A PLAIN NAME` to `GP.FN CALLS NESTED TOO DEEPLY`;
  - `gpbank.asm`, `gpbstr.asm`, `gpbstrflush.asm`, `gpbstrpool.asm` — six on regions and banked text,
    `TOO MANY GP.BANKED REGIONS` among them;
  - `GP.ASM LOW NEEDS #SYMFILE`, `ON GOSUB IN OR OUT OF GP.BANKED`,
    `OBJECT NAME TOO LONG FOR AN OVERLAY` and `NO RUNTIME IMAGE`;
  - seven `INTERNAL ERROR ...` strings. These are compiler bugs, and one line saying so covers them.

Find the full set with:

    grep -rn '\.text[[:space:]]*"[A-Z][A-Z .#$]\{5,\}"' source/compiler/source source/application/source

The subsection goes last in §7, after "Staying inside it", so the memory subsections still read in
order. For `OUT OF MEMORY` and `PROGRAM TOO BIG` it points at "`OUT OF MEMORY`" and at `LOW FREE` in
"What GPC prints when it finishes" rather than repeating them.

### `BASLOAD-GPC` has no way to be told what to compile — DONE

**BUILT 08/09/26.** The BASIC launcher, the first of the two options below. `BASLOAD-GPC/frontend/
BASLOAD-GPC.BASL` asks for a name, pokes it, `SYS`es and prints what comes back, then asks again; an
empty answer quits. It is tokenised by the engine it fronts (`build.py front`) and tested end to
end by `test/runfront.py`, with a fixed-answer variant generated off the real source — the only way
to drive an interactive program headlessly.

**The engine is `BASLOAD-GPC.BIN` now and the front end is `BASLOAD-GPC.PRG`**, the same division as
`GPC.BIN` and `GPC.PRG`: the name a person types belongs to the thing a person runs. Every caller
moved with it — `test/runtest.py`, `source/gpc/build_basl.py`, and `build_basl.py` stages both files
into `source/drive/`.

The open questions closed as: **device 8, not asked for**; **an empty answer quits**, rather than
error 2; **no last-name offer and no directory listing** — a bare prompt. The name is re-poked on
every pass, because the engine answers in the buffer it was asked in.

**No assembly, and the poked-name path is untouched** — a caller that sets up the ABI itself gets
exactly what it always did. The second option below was not taken, and needs no decision now.

The record of the choice, for anyone reopening it:

- **A BASIC launcher that asks and pokes** — **this is what shipped.** No assembly at all, it works
  against the engine unchanged, and it is the same shape `runtest.py` already generates. Costs a
  second file to ship and load.
- **Prompting inside the PRG** — `main_entry` branches to `no_file` on a zero length, so the hook is
  there: print, read into `file_main_name`, set `file_main_len`, fall through to `loader_run`
  instead of returning 2. One file, no BASIC stub, but it is assembly in the vendored fork (see the
  standing order in [Ask before writing asm](docs/memory/ask-before-writing-asm.md)).

Still open, and small: `release.sh` does not ship BASLOAD at all yet — neither file is in the zip.

### `BASLOAD-GPC` chains to `.GPC.NEXT` on exit — NOT STARTED, asked 2026-09-25

When `BASLOAD-GPC.PRG` quits, it looks for a file named `.GPC.NEXT` on the current drive. If the file
exists, the front end LOADs it as it exits. If not, it ends as it does today.

The hook goes in the front end's `QUIT`, not in the engine. `BASLOAD-GPC.BIN` returns to its caller
and knows nothing about exiting.

Open before writing it:

- Is `.GPC.NEXT` the program to LOAD, or a text file that names it? A name inside lets a folder
  chain to `/GPC/GPC.PRG` without a copy.
- Does it RUN after the LOAD? A LOAD from a running program restarts it, so a PRG runs; a `,8,1`
  binary does not.
- Is the file deleted after use, so a stale one cannot hijack the next session?
- Where it is looked for: the current directory only, or the tool home as well.

## Samples

A `GPC-BASIC-TOOLS-SRC/` tree of real programs that show off what the compiler buys you, one directory per sample
with its own `readme.md`. `make samples` mirrors the whole tree into `source/drive/samples/` (the emulator
drive and the root of the release zip), so every sample is runnable in the emulator and ships in the
release; `GPC-BASIC-TOOLS-SRC/` is the tracked master and `source/drive/samples/` is a wiped-and-recopied build
artifact. Two exist:

- **`GPC-BASIC-TOOLS-SRC/prg2basload/`** — the X16 ROM BASLOAD detokenizer written as BASLOAD source, whose own
  header measures the win: the 919-line, 17,883-byte paint program converts in 12:22 interpreted and
  1:51 compiled, ~6.7x. The template: a genuinely useful program, plus a readme that names the speed
  number rather than asserting "it's faster".
- **`GPC-BASIC-TOOLS-SRC/editor/`** — GPC EDIT, an MS-DOS-EDIT-styled text/Markdown editor whose two renderers are
  inline `GP.ASM`. The speed number it names: a text row 2320 → **18.8** jiffies/1000 renders, a chrome
  field 2538 → **23.3** — a full-screen repaint from ~1.2 s to ~10 ms. Unshelved and shipped 2026-08-30
  (see the findings below).

### LOAD chaining — what outlived the variable carry

`GPC-BASIC-TOOLS-SRC/shared-vars/` was deleted on 2026-09-12 along with the carry it demonstrated; a chained
program now clears memory on entry. See [[load-chain-clears-memory]]. Three of its measurements
outlive it:

- **Interpreted, variables do NOT survive a program-mode `LOAD` on the X16** (they come back
  zero/empty). Compiled now matches the interpreter, which is the whole point of the removal.
- **The compiler assigns variable addresses by first appearance**, so two programs that first touch
  the same variables in a different order lay them out differently. Nothing crosses a chain now,
  but the rule still governs `{VAR}` in `GP.ASM`.
- SHARED-mode compiled programs are tiny (~0.5K each) because they share one `GPC.RT.nnn.BIN` (~11K).
  `GPC-BASIC-TOOLS-SRC/cruncher/` is the chaining example that remains; it passes state through `CRUNCH.INPUT`.

### Editor sample — DONE, and it closed the prog8 render question

`GPC-BASIC-TOOLS-SRC/editor/` (`EDITOR.BASL` + `STORE.BASL`, readme with the measurements). Shelved on branch
`editor-sample` on 2026-07-21 because the perf question driving it was unanswered; unshelved and
finished 2026-08-30, when `GP.ASM` made the answer buildable.

- **It compiled on the current engine untouched.** The shelved source needed no porting — the whole
  cost of bringing it forward was a real `TEST.MD` fixture (the committed one was a stray copy of
  `GPC.BASL`, so the self-check's find assertions were passing over a document with no "bullet" and no
  "markdown" in it) and the move to `GPC-BASIC-TOOLS-SRC/`.
- **M5 shipped** — relocated to `GPC-BASIC-TOOLS-SRC/editor/`, real sample `.md`, `readme.md` naming the numbers,
  picked up by `make samples`, self-check green (`M4 OK`).
- **The speed fix is `GP.ASM`, not the block-blit command this entry used to recommend.** The old
  recommendation was a native built-in that streams a row buffer to `DATA0`, chosen to dodge inline
  ASM's authoring and ABI hazards. `GP.ASM` shipped first and dodges them by itself, so the block-blit
  command is **not needed** — and it would have cost runtime bytes in every program, which `GP.ASM`
  does not. Measured with both versions in one program (`BENCHROWS.BASL`, real speed, loop floor
  subtracted, cells read back and blanked between variants): text row **2320 → 18.8** jiffies/1000
  (123×, ~31 cycles/cell), chrome field **2538 → 23.3** (109×). P-code went *down*, 7190 → 7101
  bytes, and on the assembly alone the program was still `GP-BASIC OUT`.
- **The key dispatch is `GP.SELECT`, and that is what made it `GP-BASIC IN`.** `ED.DISPATCH.KEY` replaced
  an eighteen-deep `IF` ladder; the select is **9 bytes** of p-code, but one core keyword pulls in
  the whole 2 KB GP block — `RT 12031 → 14079`, object 19,134 → 21,647, max p-code 18,432 → 16,384.
  A readability trade, taken deliberately. The two ranged keys (Commodore+letter, printable) live in
  `ED.KEY.RANGE` off `GP.OTHER`, because `GP.CASE` takes a list of expressions and not a range.
  Nothing jumps out of the select: `GP.ENDSEL` releases the selector frame, and the self-check runs
  400 consecutive dispatches to prove none leaks.
- **It is now faster than the editor it was losing to.** prog8's `x16-MSEDIT` real render loop is 67
  jiffies/1000 rows; this is 18.8 — **3.6× faster** — and within 1.4× of the hand-assembled raw-write
  floor of 13, which does no bounds check and no space padding. The cause was settled earlier and is
  written up in `docs/blitz/inline-asm-feasibility.md`: same VERA path both sides, the gap was pure
  codegen.
- **What it cost the compiler: six bytes.** `{VAR}` took letters and digits only, so `{DOC.GOT.OFF}`
  read the name as `DOC` and reported `UNKNOWN VARIABLE IN {}` with nothing pointing at the dot —
  and dotted names are the house style precisely because they dodge BASLOAD's keyword trap.
  `AsmParseBrace` now takes `.` as a name character. Underscore, the other character BASLOAD allows,
  is deliberately still out: what byte it arrives as through PETSCII was never measured.

### Editor sample: PETSCII — DONE, and the encoding boundary is at the disk

`GPC-BASIC-TOOLS-SRC/editor/` moved off ISO onto **charset 3, PET upper/lower**, on 2026-08-31. The rule:
**PETSCII on disk, ASCII everywhere above it.**

The renderers write document bytes straight into VERA, where a tile index is a *screen* code, so
`ED.PETFONT` re-orders the 2 KB charset at VRAM `$1:F000` — glyph *N* becomes the glyph for code
*N* — and a byte is its own tile index again, exactly as ISO gave for free. Both `GP.ASM` blocks are
untouched and still cost **zero cycles a cell**; translating in the renderer would have been
`TAX` + `LDA table,X` = 6 cycles on 31, about 19% of the render, forever.

**Re-ordered to ASCII, not to PETSCII, and getting that backwards is the trap.** BASLOAD writes
string literals through as the source's own bytes, so every literal in `EDITOR.BASL` is ASCII and no
directive changes it. A PETSCII-ordered font renders all of them case-swapped *and* stops find
matching its own needles — which is exactly what the self-check reported (`Not found: bullet`, with
`62 75 6C 6C 65 74` in the PRG against `42 55 4C 4C 45 54` in the file). In ASCII order the
permutation is also far smaller: `$20-$3F` and the capitals `$41-$5A` are already in place, so only
38 glyphs move and, unlike the PETSCII map, there is no cycle and no staging buffer.

Conversions live at the boundary, never per cell: `DOC.LOADFILE` per character, `DOC.TOPETSCII` per
line at save, `ED.KEY.RANGE` per keystroke (`GET` returns `$41-$5A` lower, `$C1-$DA` upper — the old
`32..126` printable test dropped every capital).

Verified: 256/256 glyphs re-indexed with zero mismatches, and a load→save round trip is byte-for-byte
identical to the original apart from `PRINT#` writing CR where the fixture had LF.

**Still open — reading files that are ASCII on disk.** The editor now assumes disk files are PETSCII.
Opening something authored on the host shows every letter case-swapped. Detecting encoding on load
(no byte in `$61-$7A` is a decent PETSCII tell, since that run is graphics) or offering it as a
command would fix it. `TEST.MD` was converted in place; `git show HEAD~1:GPC-BASIC-TOOLS-SRC/editor/TEST.MD` is
the ASCII original and the swap is its own inverse.

### Ideas for more samples — TODO

Candidates, each meant to demonstrate one concrete reason to reach for the compiler:

- **A benchmark pair** — the same program shipped as `FOO.PRG` (interpreted) and `C.FOO.PRG` (compiled)
  next to each other on the disk, with a one-screen driver that times both off `TI` and prints the
  ratio. `bench/` already has the numbers; this makes them runnable by a user on real hardware.
- **A graphics / demo program** where the interpreter is visibly too slow — something animating with
  `RECT`/`OVAL`/`LINE` or the sprite keywords that stutters interpreted and runs smooth compiled, so
  the speedup is *seen*, not read off a clock.
- **A tight numeric loop** (Mandelbrot, a sieve, a fractal) — the case the compiler helps most, since
  it is all float math and control flow with no I/O to hide behind.
- **Something using the X16 hardware keywords** the compiler now supports (`MOD`, `OVAL`/`RING`, tiles,
  `FMPLAY`/`PSGPLAY`) so the samples double as a living check that those handlers still work.
- **A "convert an old C64/CBM BASIC program and compile it" walkthrough** — feed a tokenised program
  through PRG2BASLOAD to get BASLOAD source, then compile that with GPC. Ties the first sample to the
  rest and shows the whole pipeline end to end.

## To check

### Check GPC.ERR — DONE

`GPC.ERR` (the runtime error decoder; `source/drive/GPC.ERR.BASL` → `GPC.ERR.PRG`, freshened on release by
`build_basl.py GPC.ERR.BASL GPC.ERR.PRG`) was given a pass. **Both halves check out, and the pass found
a bug in the runtime rather than in GPC.ERR** — see "A runtime error named the line after the one that
failed" below.

- **The `.PRG` is up to date with its `.BASL`.** Rebuilt through BASLOAD under a scratch name: 1949
  bytes both, and the only differing bytes are offsets 1947-1948 — exactly the two nondeterministic
  trailing bytes past the end marker that `build_basl.py` documents.
- **The decoding is right, 16/16**, checked against answers computed independently from the map file:
  a real error address, a whole `<err> @ $XXXX` line pasted in, an address with no `$` sigil, exact line
  starts, the last byte of a line's range, `$0000` (before the first mapped line), and the 65024/65535
  setup-code entries. The boundary pair is the one that matters and it is exact: `$0041` → line 80 and
  `$0042` → line 90 are adjacent bytes across a line edge.

**`-bas` cannot drive GPC.ERR as shipped, and that is a harness limit, not a fault.** Both `GPC.ERR` and
`GPC.PRG` open with `GOSUB CLEAR.KB`, and a `GET`-drain loop eats the *entire* remaining paste — measured,
a 46-character tail after `RUN` vanished completely and the program then waited forever at its first
prompt. `-pastewarp`, and dropping `-warp`, change nothing. To test it headlessly, rebuild the same
`.BASL` with only `CLEAR.KB` stubbed to a bare `RETURN` and drive that; the decode logic under test is
untouched. (`LINPUT` programs such as `source/drive/MD5` are unaffected — no drain loop.)

### `STASH.SLOT` — more than one rectangle in the same bank. BUILT 07/09/26

**Shipped**, at **27 bytes** of p-code measured against the same body (543 -> 570). `STASH.SLOT`
in, default 0; `STASH.NEXT` out. The `GP.ASM` blobs did not change at all.

**The name below could not be used: `STASH.AT` is already the computed VRAM row address inside
`STASH.WALK`.** The internal is now `STASH.ORG` rather than `STASH.HEAD`, because `STASH.HEADER`
exists and one name being a prefix of the other fails silently rather than loudly.

Six assertions in `source/scratch/stashvram/SLOTT.BASL`. Two worth naming: a save with `STASH.SLOT` never
mentioned behaves exactly as before, and a rectangle saved at offset 8000 round-trips — the
signed-`%` case the entry below predicted, and it holds.

The original entry follows.

One `STASH` owns a whole bank today, so two nested dialogs need two banks. The bank is 8,192 bytes
and a dialog is a few hundred: `GUI.OPEN` stashing a 30x8 panel uses 964 of them and wastes the rest.

**Two variables, and no assembly.**

```
   in   STASH.AT       byte offset into the bank window. Default 0 -- every existing
                       caller keeps today's behaviour with no change
   out  STASH.NEXT     STASH.AT + 4 + W * H * 2, the offset just past what was written
```

Feed `STASH.NEXT` back in as the next `STASH.AT` and a bank holds a stack of rectangles. That is a
bump allocator in two variables with no table, and release is LIFO by remembering the offset — the
same scheme the `STASHVRAM` entry below argues for, which is a reason to make the two agree now.

**What changes, all of it BASL:**

- `STASH.SAVE`'s four header `POKE`s and `STASH.RESTORE`'s four `PEEK`s move to
  `STASH.WINDOW + STASH.AT`.
- `STASH.WALK` line 1: `STASH.DEST% = STASH.WINDOW + STASH.HEADER + STASH.AT`.
- `STASH.SETUP`'s fit test becomes `BYTES * H + HEADER + AT > MAXBYTES`, so a rectangle that would
  run off the end of the bank is still refused before the first write with `STASH.OK = 0`.

The `GP.ASM` blobs do not change at all. They are handed a destination address and a count; the
address is worked out in BASIC, which is what the module's own header says the split is for.

**Test the arithmetic at the top of the bank.** `STASH.DEST%` is a `%` — signed 16-bit — and
`$A000` is already past 32,767, so it works today by bit pattern rather than by value. An offset that
carries the sum toward `$BFFF` is the case to check before trusting it. That family of traps has
already produced `OUT OF RANGE` once, in `AND`.

**Nothing checks that two saves do not overlap.** The offsets are the caller's to keep straight, the
same way the bank number is now. Restoring the wrong offset restores whatever is there: the header
describes its size, not its identity. A magic byte would catch it and would change the four-byte
header format, so decide that when adding it, not after.

**The caller that wants it is `GUI`.** Nested dialogs keep one offset per level and one bank for the
lot, instead of one bank per level — and `GUI.SHADOW` above enlarges every stashed rectangle, which
makes the waste worse.

### `STASHVRAM.INC.BL` — a handle-based VRAM store. BUILT 07/09/26

**Shipped** as `STASHVRAM.INC.BL` (**1,697 bytes**) and `STASHVRAMGC.INC.BL` (**316**), measured
against a baseline with the same body. Rectangles and blobs both, a bump allocator on 256-byte
pages, LIFO release, and the compactor in its own file. **No `GP.ASM`, so no `#SYMFILE`** — the
thing `STASH` cannot fix. It executes no `BANK` either, so it runs inside a `GP.BANKED` region:
tested, `source/scratch/stashvram/SVB.BASL`, 4/4.

**The risk this entry said to retire first was retired first, and everything passed** —
`source/scratch/stashvram/SVGATE.BASL`, 8/8. See [[vram-to-vram-memory-copy-limits]]. The three that
mattered: VERA's auto-increment DOES carry into bit 16 (nothing in the tree had ever crossed
`$10000` mid-transfer); 15,360 bytes in one call is exact, across that line, both directions; and
an overlapping slide DOWNWARD is safe, which is what the compactor does.

**This entry undercounted the prior art.** `BMX.PALCOPY` proves 512 bytes, but
`HELP.PAGE.SHIFT` (`GPB.HELP.BASL:835`) already shipped the same trick at **4,480 bytes** in one
call, benchmarked at 1.6 jiffies against `STASH`'s 11.0. It is the template, not just a proof.

Pages rather than bytes are what let a handle's address live in an ordinary `%`: a page number
reaches 511 where a 17-bit VRAM address would not. `SV.MAX` handles, and the caller `DIM`s
`SV.PAGE%` and `SV.PAGES%` — a `%` array is **two** bytes an element, see
[[array-element-sizes-measured]], which is a live trap this build walked into.

**Still open:** `GUI.OPEN` has not been moved onto it, and `BMX.STASH` defaults to `$13000`,
inside the default `SV.BASE`/`SV.TOP` window — a program using both must move one.

The original proposal follows.

A second stash whose backing store is spare VRAM instead of a RAM bank, addressed by
handle so a program can hold many at once. `STASH.INC.BL` stays as it is: banked RAM is `PEEK`able
and survives a screen-mode change, VRAM is 11x bigger and faster and does neither.

- **It needs no `GP.ASM`, and that is the main argument for it.** The cells never leave VRAM: point
  ADDR0 at the map and ADDR1 at the spare region, r0/r1 = `$9F23`/`$9F24`, count in r2,
  `GP.CALL $FEE7`. The KERNAL does not step a pointer inside `$9F00`-`$9FFF`, so VERA's own
  auto-increment walks both ends. `BMX.PALCOPY` is the worked example. No CPU byte loop means no
  blob, and no blob means no `#SYMFILE` requirement — the sharpest edge on `STASH` today.
- **A map-width rectangle is ONE call.** Map rows are contiguous at 128 cells = 256 bytes, so a full
  80x60 save is 15,360 bytes in one `memory_copy` rather than 9,600 in sixty. Narrower rectangles
  still need the per-row walk; `STASH.WALK` already has that arithmetic and asks VERA for
  `L1_CONFIG`/`L1_MAPBASE` rather than assuming the mode. Reuse it.
- **Handles are a main-RAM table**, and the point of them is that nothing outside the table holds a
  VRAM pointer. **A handle's address CANNOT be an `A%` element** — `%` is signed 16-bit and a VRAM
  address is 17. Untyped array (6 bytes an element), or page plus offset in two `%` arrays (4). Size
  the table first: it is workspace, and workspace is the budget that binds.
- **Allocation: bump pointer, LIFO release.** Panels nest and close in reverse order, so free is a
  pointer decrement and fragmentation never arises.
- **"Garbage collection" is a compactor, not a tracer.** Liveness is known from the table, not
  discovered, so there is no mark phase: walk live blocks in address order, slide each down to the
  low-water mark with one `memory_copy`, rewrite the table. Destination below source, so overlap is
  safe. Put it in `STASHVRAMGC.INC.BL` — a BASL module has no dead code elimination, so a compactor
  nobody calls is compiled into every program that includes the module. Never call it automatically.
- **Two faces on one allocator.** Rectangles (the `STASH` job) and blobs streamed from a RAM address
  are the same allocation problem, and the blob face is what makes the undo buffer below fall out of
  this module for nothing.
- **Traps to design around.** `#DEFINE` takes a signed int16, so no VRAM address past `$FFFF` can be
  one — `BMX.STASH` hit this; base and limit are runtime variables the caller sets. The 17th address
  bit rides in bit 0 of ADDRH beside the auto-increment nibble, and `GP.HIBYTE`/`GP.LOBYTE` only
  reach 65,535 — take bit 16 off first (`B = INT(P/65536) : P16 = P - B*65536`), then split `P16`. `memory_copy`'s count is 16-bit, so a
  blob face has to chunk above 65,535. There is no allocator but this one and no collision check, so
  `SV.BASE`/`SV.TOP` need sane defaults and `SV.RESET` has to exist — a mode change re-uploads the
  charset and can re-lay the map.

**Retire one risk before designing anything else:** confirm `memory_copy` holds with BOTH pointers
parked on VERA data ports at a large count. `BMX.PALCOPY` only proves it at 512 bytes. Copy 15,360
between two VRAM regions, read back scattered cells, compare against the same move done a byte at a
time.

### Undo buffer in VRAM — `GPC-BASIC-TOOLS-SRC/editor`

The editor has no undo (`GPC-BASIC-TOOLS-SRC/editor/readme.md` says so). VRAM is where to look first: 128K that
costs nothing from the 17,152-byte p-code budget and nothing from the workspace, and that bank
switching and string garbage collection cannot touch.

- **Free window today.** The editor's layer 0 map is at `$00000` (`ED.LAYERS`), 16,384 B at 128x64;
  layer 1's map is `$1B000`-`$1EFFF`; the charset is `$1F000`-`$1F7FF` and `ED.PETFONT` rewrites it;
  PSG, palette and sprite attributes sit above `$1F9C0`. That leaves `$04000`-`$1AFFF`, about **92K**.
  Raising `ED.MAP.H` for more hardware scroll room grows layer 0's map — 128x256 is 64K and ends at
  `$0FFFF`, cutting the window to 44K. Cost the two together, not separately.
- **The access pattern fits.** Undo is append-only, written once and read only on an undo, which is
  what a port-addressed store is good at: one access per byte with auto-increment, and KERNAL
  `memory_copy` `$FEE7` moves a whole record in one call with r0 or r1 pointed at `$9F23` (it does not
  step a pointer inside `$9F00`-`$9FFF`). Random access per item is where VRAM stops paying.
- **The index is the real cost.** Offset, length and type per record live in main RAM, and that is
  workspace — the budget that actually binds. Size it before anything else.
- **No allocator and no collision check.** A screen-mode change re-uploads the charset and can re-lay
  the map. Decide whether an undo buffer is invalidated on a mode change or placed clear of one.
- **Compare with a RAM bank per N records** — 8,192 B each, `PEEK`able at a real address, slower to
  bulk-move, and limited to the 63 banks a 512K machine has.

## Build / infrastructure

### Rebuild GPC.GUI — TODO

`GPC.GUI.BASL` writes `NOSTRIP` to `GPC.INPUT` line 5 when its DEAD setting is N (commit 6f65e95).
The tracked `GPC.GUI.PRG` predates that change, so with DEAD off it still writes a blank line 5,
and a blank line 5 now removes dead code. Tokenise and compile it, then check that DEAD off keeps
the dead code.

### Update README.md before a release — TODO

The repository README is the maintainer-facing document and nothing regenerates it, so it goes stale
quietly. Read it against the tree at the top of every release:

- **The name-register check under *Testing*.** It moved there on 2026-09-05, out of
  `GP-BASIC.GLOBALS.md` §6, because that file is generated into the on-machine help and the X16 has
  no Python. Anything else in that class belongs here too: a script, a `make` target, a host-side
  tool. The rule is that `GPC-BASIC/*.md` carries only what a person reading the help on the machine
  can act on.
- **Repository layout**, against what is actually in the tree.
- **Runtime footprint** and **How big a program can it compile?**, against a fresh `OK CODE ... FREE
  ... RT ...` line rather than the numbers already written down.
- **Status**, against what shipped.

### NOTHING BUILDS THE EXAMPLES, so one was broken for weeks

Split out of the retired-keyword bug on 2026-09-03, because that defect is fixed and this is not.
Twelve `.EXP.BL` files and eight `.INC.BL` modules are the documentation, and `make` builds none of
them. `SCREEN.EXP.BL` called `GP.STASH` from `15d90eb` until somebody happened to look; the compiler
now refuses such a file outright, so a target that merely tokenises and compiles each example
headlessly would catch the next one the day it lands. The harness exists already in
`scratchpad/edbuild.py`.

**`OK CODE` is not the whole test** — that was the original point. Run
`source/common-scripts/deferscan.py` over each object too: it walks the p-code by real instruction
size and reports every `.deferror` (token 234) with its source line out of the `M.<name>` map, which
catches a statement that deferred for some *other* reason. Budget roughly 70s an example.

### A MASTER COMPILER: preprocess, BASLOAD, GPC -- one command

Asked 2026-09-02. Three steps, of which only the middle two exist today and neither is driven by
anything but a hand-run script:

1. **A preprocessor that decides the `#INCLUDE` list from the source itself** -- pulling a module in
   when the program uses it, and leaving it out when it does not.
2. **Run BASLOAD** (tokenise `.BASL` -> `.PRG`), which `source/gpc/build_basl.py` already does.
3. **Run GPC** on the result, which the headless harness already does.

**Step 1 is the one worth having, and today measured exactly why.** A program pays for every line of
every module it includes, in p-code AND therefore in workspace -- the workspace is what is left after
the object code, so **256 bytes of unused library is 256 bytes the running program does not get**.
Two numbers from the same afternoon: `STRCASE.INC.BL` cost **200 bytes** and the editor used ONE of
its five modes; compiling the self-check out of the editor moved it **16,497 -> 12,882 bytes and the
workspace 4,608 -> 8,192**. Dead code is not free here, it is the scarcest thing there is.

**And one from 07/09/26, which is the sharpest case in the tree.** Moving the three trims out of
`STRCASE.INC.BL` into `STRINGS.INC.BL` left `STRCASE` at **87 bytes** (from 200) and `STRINGS` at
**633** (from 438, the trims plus the new `STR.SPLICE`). Every program that only folds case got
**113 bytes back** -- `GPC-HELP` measured 11,173 -> 11,060 -- and `GPBMODS`, which carries both
modules, came out at **19,804 either way, exactly break-even**. But `CRUNCHER.BASL` calls two trims
and nothing else in `STRINGS`, and paid **4,400 -> 4,893, +493 bytes**, for `PADR`, `PADL`, `PADC`,
`SPLIT`, `REPLACE`, `SPLICE` and `PET2SCR` that it never calls. That is a tenth of the program, and
per-routine elimination is the whole of the fix.

**A second lesson from the same afternoon, about where the p-code goes.** `STR.SPLICE` was built in
`GP.ASM` first: **~280 bytes**, and it could overwrite and delete but never INSERT, because in-place
work only ever gets the block and cannot grow a string. Rewritten as the one BASIC line it replaces
-- `LEFT$ + SUB$ + MID$` -- it does all three in **~40 bytes**. Assembly earns its place on a loop
or a bulk move, not on an operation BASIC already spells in one statement; the trims stay assembly
because they only ever SHRINK, which is the half in-place can do.

**The scan is reliable because of the house style, which was not designed for this but pays for it.**
Every module owns a dotted namespace -- `STRCASE.*`, `MENUVERT.*`, `STR.*`, `GUI.*` -- so "is this
module used" is "does any identifier with its prefix appear outside its own file". Include guards
(`#IFNDEF x.DEFS`) already make double inclusion harmless, so the preprocessor only ever has to add
or omit, never de-duplicate. Dependencies are transitive (`GUI` uses `MENUVERT`, `STASH`, `THEME`),
so iterate to a fixpoint rather than scanning once.

**The bigger prize, and the harder half: per-ROUTINE elimination inside a module.** `STRINGS` is ten
routines and the cruncher wants two; `STRCASE` is one `GP.ASM` body plus two modes, and the editor
wants `UPPER`. A blob reached through ONE label and a mode variable can never be cut down -- the
modes are one routine to any scanner -- which is why `STR.TRIM` / `STR.LTRIM` / `STR.RTRIM` were
given three entry labels over one shared body when they moved, and why new assembly should be
written one routine per label from the start. The house layout makes it tractable -- one
label per routine, a `GOTO x.MODULE.END` skip at the top, parameters documented in the banner -- so a
scanner can bracket a routine by its label and drop the ones nothing calls. Do the module-level cut
first; it is most of the win for a fraction of the risk.

**Two things it must not do.** It must not rewrite the user's file (emit a build artifact and leave
the source alone -- `#SAVEAS` already names the output), and it must not silently drop something
reached only through a computed `GOSUB`/`ON x GOSUB`. Neither exists in the current libraries, but a
scanner that assumes it will be wrong eventually, so warn rather than assume.

Related, and the reason it matters: [[program-too-big-fires-early]] and the release-build split in
`GPC-BASIC-TOOLS-SRC/editor/EDITOR.BASL` (`#IFNDEF ED.RELEASE`).

- Copy the object code *down* after compiling, rather than leaving it above the compiler and its
  libraries (must stay on a page boundary). **The part that matters is DONE** — a saved `OBJECT.PRG`
  already reclaims the compiler's ~5.5K: `WriteObjectCode` writes runtime + object as two pieces so the
  object lands at `ObjectBase` on reload, with an adaptive low workspace (commit "Reclaim the compiler's
  memory from compiled programs"). What is *not* done is the in-memory "RUN the compiler a second time"
  path, which still runs the object where it was generated (up at `FreeMemory`, workspace hardcoded at
  `$8000`). **Parked as a low-value dev-path cleanup:** it only affects testing a program in the
  compiler's own memory without reloading the saved file — the shipped `OBJECT.PRG` is unaffected. The
  one real wrinkle is a size ceiling on that path (object code over ~14K grows past `$8000` and the
  in-memory run's workspace stomps it, even though the saved file is fine). If it is ever worth doing:
  insert a `RelocateObject` routine *below* `ObjectBase` (so the copy cannot overwrite itself), reached
  by the NOP fall-through `PatchOutCompile` already leaves at `StartCode`; guard it on `RunCodePage+1
  == FreeMemory>>8` (false in the saved file, so it self-skips), forward-copy `FreeMemory`→`ObjectBase`
  (dst < src, overlap-safe), patch the `RunCodePage`/`RunWorkspacePage` immediates in RAM, then fall
  through to run. Length must come from `newWorkspacePage` (a code-section byte that survives), not
  `objPtr` (zero page, gone once BASIC re-runs).
- **`release` copied `CHANGES.txt` unconditionally** — the original author's 2023 changelog, deleted
  in "Del old files from previous build". `make libs` then failed at the packaging step, well after
  the assembler had already succeeded, which reads like a build break but is not one. It is copied
  only if present now. Same class as the five blockers that once made this repo unbuildable anywhere:
  a recipe asserting on a file nothing guarantees.

## String heap reclaim — PARKED 2026-09-09, measured

**Can we force garbage collection? Measured: there is almost nothing to collect.** The heap
reaches a steady-state working set and stops. In a 20-variable churn test (8 rounds x 20
reassignments, lengths 1..80) the floor stopped descending at round 4 and never moved again
through rounds 5-8, nor through 240 pathological long/short alternations after that. Dead
blocks stabilised at 12 / 503 B. `StringConcrete`'s scavenger is doing its job.

Where the heap actually goes, three workloads (the probe walks the block chain; blocks tile the
heap exactly from `stringHighMemory` up to `storeEndHigh:00`):

| workload | heap | in use | live slack | dead | headers |
|---|---|---|---|---|---|
| editor, CORE self-check | 704 B | 32.5% | **57.1%** | 10.4% | 8.9% |
| editor, OPT self-check (find/goto/new) | 1,240 B | 46.5% | **53.5%** | **0.0%** | 10.9% |
| churn plateau | 2,737 B | 30.5% | **47.5%** | 18.4% | 3.6% |
| churn after alternation | 2,863 B | 60.1% | 19.4% | 20.4% | 3.6% |

**On the editor's FIND path the heap grew 590 -> 1,240 B with ZERO dead blocks.** Every one of
those 650 bytes went into live blocks. A collector would have returned nothing at all. Live
slack — capacity a live variable holds and will never use again — is the bigger number in every
run, and no GC can touch it.

So the goal is not "make FRE go back up" (FRE only rises if the floor rises, and that is worth
0-503 B). It is **lower the plateau**.

### The runtime plan, if it is ever worth doing

Costed against ~200 usable bytes of page cushion below `GPBase $3800` (last core symbol is
`FloatTangent` at `$36f5`, so 267 B minus its body). Under the cushion these cost every compiled
program *nothing*; cross it and every program loses 256 B, which wipes out the gain. That is why
they should land as one change, and why the cushion must be re-measured first.

| | RT bytes | Gain |
|---|---|---|
| Tune the expansion constants (`lsr a` = 1.5x, `cmp #10` = min, in `strings/concrete.asm`) | **0** | unknown until A/B'd; slack is 48-57% of the heap |
| Coalesce + split dead blocks in the scavenger walk | ~50 | 585 B reusable instead of 13 scraps |
| `A$ = ""` frees the block | ~15 | ~340 B on the editor, ~556 B on churn |
| Pop dead blocks off the bottom of the heap | ~15 | 0 alone; with the above, this is what makes FRE rise |
| Compaction | ~200+ | 0-503 B. **Not worth it.** |

**Coalescing is the surprise.** In a synthetic grow-every-third pattern the corpses were all
isolated. Under realistic churn they cluster hard — runs of **[5, 4, 4]**, with 100% of dead
bytes in runs of 2+:

```
5 corpses -> one free block of 233 B   (largest member alone:  79)
4 corpses -> one free block of 192 B   (largest member alone:  72)
4 corpses -> one free block of 160 B   (largest member alone:  64)
```

Today the largest reusable corpse is 79 B; merged it would be 230. An ask for 100 B has to take
the ceiling down even though 585 B of corpses sit there in three contiguous lumps. Constraint:
`MaxLen` is one byte, so a merged block caps at **255 usable** — the merge loop must stop there.
Splitting has to land with coalescing, or first-fit hands a 230 B block to a 12-char string.

**`A$ = ""` freeing needs no compiler change and no new keyword.** `WriteStringZTemp0Sub` already
holds the owner slot in `zTemp0`; if the incoming length is zero, set control bit 7 and store
`$0000`. `read_string.asm` already renders a null slot as `""`. (A `GP.FREE` *statement* would be
the wrong shape — it needs the string-variable-address compile deliberately deleted on 01/09/26
for 188 B plus a page of `ObjectBase`.) Risk: `A$ = "" : FOR ... : A$ = A$ + CHR$(c)` would free
and regrow every pass; if that matters, free only when `MaxLen >= 32`.

**Pop-the-bottom measured worthless alone** — 0 B in all four dumps, the bottom block was live
every time. It only earns its place after coalescing and freeing exist, when a freed buffer *is*
the bottom run.

**Compaction is ruled out**, not deferred: 503 B at the churn plateau, 0 B on the editor's real
path, against 2 bytes a block of back-pointers, a safe-point statement (the numeric stack holds
`block+2` pointers mid-expression), and invalidating every `GP.STRPTR` address the modules hold.
Revisit only if a workload shows a lot of dead space *and* no room to lower the plateau.

### What a program can do today, with no compiler change

**Give every string variable its longest value once, at startup.** Measured on the same churn
workload:

| | FRE | blocks | dead |
|---|---|---|---|
| natural growth | 20,054 | 34 | 13 blocks / 585 B |
| pre-sized first | **20,271** | **21** | **0** |

**+217 B and zero corpses ever**, stable from the first statement. Why: a variable first assigned
5 chars gets a 10-byte block, then grows 10 -> 30 -> 75 -> 123, abandoning each one. That chain is
~124 B of corpses per variable and it is the whole `[5,4,4]` dead-run pattern.

**Pre-size to the REAL max, not the theoretical max.** Corpses are reusable; permanently-held
slack is not. Oversizing loses. And there is no `RPT$`/`STRING$` in this BASIC (only `CHR$ STR$
LEFT$ RIGHT$ MID$`), so the pre-size must be a literal, which costs its length in object bytes.

Swept the tree: 57 string variables have a short first assignment, but the ones that cost are the
**11 per-character growth loops**, and 4 of those are test-only.

Shipped, worth fixing (memory *and* speed — one allocation per character):

| file | line | variable |
|---|---|---|
| `GPC-BASIC-TOOLS-SRC/editor/ED-STORE.BASL` | 143 | `LINE.TEXT$ + CHR$()` per char (loader) |
| `GPC-BASIC-TOOLS-SRC/editor/ED-STORE.BASL` | 349 | `DOC.OUT$ + CHR$()` per char (saver) |
| `GPC-BASIC-TOOLS-SRC/XBASE/GPC-BASIC/DBFILE.INC.BL` | 129 | `DBFILE.S$ + CHR$()` per byte |
| `GPC-BASIC-TOOLS-SRC/XBASE/GPC-BASIC/DB.INC.BL` | 460 | `DB.BUF$ + STR.STR$` |
| `GPC-BASIC-TOOLS-SRC/XBASE/XBASE.BASL` | 240, 402 | `XB.LINE$ +` |
| `GPC-BASIC-TOOLS-SRC/prg2basload/prg2basload.basl` | 919 | `INDENT$ + " "` (small) |

Ignore `EDITOR.BASL` 1095 / 1113 / 1294 / 1298 — all inside `#IFNDEF ED.RELEASE`, they do not
ship. **Next step when this is picked up:** do the editor's two, measure the delta, and only then
decide about the rest.

### How to reproduce the measurements

The probe walks the block chain and prints one line per block; a Python pass turns that into the
tables above. The harness lived in `tmp-heap/` (untracked) driven by `source/unit-tests/devprobe.py`
with `GPCWORK` pointed at that directory, per the "do not build in `source/drive/`" rule.

Three things that cost cycles and will again:

- **A SHARED build's heap pointers are `$0411`/`$0419`** (`stringHighMemory`, `storeEndHigh`),
  *not* the runtime image's `$0400`/`$0408`. `availableMemory` is `$26` in both. Have the probe
  identify them itself by checking which candidate satisfies `FRE = ceiling - availableMemory`.
- **`GPC-BASIC-TOOLS-SRC/editor/EDITOR.BASL` is committed in RELEASE mode** — all three of `ED.RELEASE`,
  `ED.NOCORE`, `ED.NOOPT` defined. A headless run then prints *nothing* and sits in the
  interactive loop, which reads exactly like a hang. Comment out `ED.RELEASE` plus one of the
  other two and set `DEBUG.MODE = 1`.
- **`MOD` is a function, not an operator.** `X MOD 79` compiles to `NOT IMPLEMENTED @ <line>`;
  `source/runtime/source/system-specific/x16/unary/mod.asm` is `MOD(dividend, divisor)`.

## Notes that are easy to lose

- The randomised test suites **cannot see a 1-ULP error** — they assert through `f.cmp`, which is
  `FloatCompare`, and that deliberately ignores the low 12 bits of a float difference. Green suites
  prove nothing about precision. To check float internals, hand-build the stack slots in a throwaway
  `.asm`, `jsr` the routine, and read the raw bytes out of the emulator's `-dump R` image.
- `x16emu` will not overwrite an existing dump — it silently writes `dump-1.bin`. Delete the old one or
  you will read stale bits.
- If the emulator exits instantly with `SDL_OpenAudioDevice failed`, that is the host's audio device,
  not the build. Pass `-sound none`.
