---
name: for-index-changed-in-the-body
description: "FIXED in runtime build 136, not released: a FOR loop went wrong when its body stored a fraction, a negative number or a divided number in the index"
metadata:
  type: project
---

When the start, the limit and the step are positive whole numbers, `FOR` marks the frame and `NEXT`
adds the step to the four mantissa bytes of the index. Up to runtime build 135 `NEXT` did that whatever
the body had stored. A fraction ended the loop. So did a whole number out of a division or `SQR`, which
has an exponent. A negative number counted down.

`NEXT` tests the status and the exponent of the index at offsets 5 and 4 of the variable. If one is not
zero it takes the general path at `_CNGeneralNext` for this pass. The mark in the frame stays, so the
loop is fast again when the body stores a whole number.

**Cost:** 7 bytes of runtime. The end test reads the limit through `runtimeStackPtr`, without a second
pointer, which pays for most of the check. An empty loop is about 1% slower. `Z=I` in the body hides it.

**Measured against ROM BASIC, 2026-12-25:** of 38 loops that change their index, 35 take the same values,
with the embedded and the shared runtime. It was 19. `I=I*1.1` and `I=I^1` differ in the last digit of
the float. `I=4294967295` in the body still wraps to 0.

**To do at the next release:** take the `FOR` index line out of the known issues in README.md, and add
the fix to RELEASE-NOTES.md.

See [[for-loop-with-a-float-start]], [[negative-fractions-round-down]] and [[gpc-for-step0-semantics]].
