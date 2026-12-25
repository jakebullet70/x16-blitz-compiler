---
name: negative-fractions-round-down
description: "FIXED in runtime build 136, not released: A%=-1.9 gave -1, and AND, OR and NOT cut a negative fraction the same way; X16 BASIC rounds down to -2"
metadata:
  type: project
---

Storing to a `%` variable, `AND`, `OR` and `NOT` round a fraction down, as `INT` and X16 BASIC do.
Up to runtime build 135 they cut it off, so `A%=-1.9` gave -1 and `-1.9 AND 255` gave 255.

- `integers.inc` has the macro `floatintegerdown`. It skips the call when exponent is 0.
  `write_int.asm`, `andor.asm` and `not.asm` use it.
- `FloatIntegerPartDown` in `integerdown.asm` adds the 1 in place. It must not touch the stack entry
  above its own: `AND` and `OR` convert their left operand while the right one is there. With the old
  `FloatAdd` in that entry, `-1.9 AND -1` gave 0.

**Cost:** 14 bytes of runtime. By instruction count a whole number is stored 19 cycles faster. A
fraction measures 100 to 130 cycles slower.

**Measured against ROM BASIC, 2026-12-25:** 48 statements give the same result, with the embedded and
the shared runtime. Of 2,400 negative sums that ought to be whole, `A%=` is right for 2,168. It was
1,922 with the fraction cut off, and ROM BASIC has 2,148. `-(N+.99)*100` went from 31 of 150 to 150.
`-SQR(N*N)` went from 126 to 42, and `-N*.1*10` from 150 to 112: those results lie a hair below the
whole number.

**Still cut toward zero:** array indices, coordinates, `POKE` values and the other arguments, which go
through `floatinteger`. `MOD` cuts too and is not compared with ROM BASIC.

**To do at the next release:** take the `A%=-1.9` line out of the known issues in README.md, and add the
fix to RELEASE-NOTES.md.

See [[release-1-2-2-progress]], [[float-compare-slack]] and [[blitz-x16-basic-conformance]].
