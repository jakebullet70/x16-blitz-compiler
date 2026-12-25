---
name: for-loop-with-a-float-start
description: "FIXED in runtime build 135, for 1.2.2: FOR I=.5 TO 3 ran once, because FOR read the wrong byte as the exponent of the index"
metadata:
  type: project
---

`FOR` takes a quick path when the index, the limit and the step are positive whole numbers and the
step fits one byte. `for.asm` tests this by `ora` of the signs and exponents. The exponent of the
index is at offset 4 of the variable. Up to 1.2.1 the code read offset 17, a byte of a later
variable, so a float index passed the test and the loop ran once.

The fault needed a float start, a whole limit and a whole step of 1 to 255: `FOR I=.5 TO 3`,
`FOR I=SQR(4) TO 5`, `FOR I=A/B TO 5`. A step with a fraction took the general path and was right.

**How to apply:** the index is read through `zTemp0` with variable offsets 0 to 5. The limit and the
step are read through `runtimeStackPtr` with frame offsets. A `dey` or `iny` across the two pointers
is wrong.

**Still to do for 1.2.2:** put the fix in RELEASE-NOTES.md.

See [[float-compare-slack]] and [[gpc-for-step0-semantics]].
