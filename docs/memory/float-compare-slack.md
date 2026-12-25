---
name: float-compare-slack
description: "FloatCompare ignores 4 bits of a float difference below 2^28 and none above, since runtime build 135, for 1.2.2; it was 12 bits everywhere, so 8200.01 = 8200.02 was true"
metadata:
  type: project
---

`=`, `<`, `>` and `NEXT` go through `FloatCompare` in `compare.asm`. Two whole numbers with exponent 0
compare exactly. With a float on either side:

- Below 268,435,456 (2^28) two numbers up to 15 units of the last bit apart are equal. That is 1
  part in 2^27 or less.
- From 2^28 up the compare is exact.

Up to 1.2.1 the slack was 4,095 units at every size. `8200.01 = 8200.02` was true, and
`FOR I=2E7 TO 2E7+5` ran far past its end.

**Measured against ROM BASIC, 2026-12-25:**

| Case | ROM | 12 bits | 4 bits | exact |
|---|---|---|---|---|
| `SQR(N*N)=N`, of 150 | 149 | 150 | 150 | 18 |
| `X-Y=rest`, amounts up to 2,000, of 60 | 21 | 60 | 56 | 21 |
| 150 sums of `.01` against `N/100` | 5 | 150 | 37 | 2 |
| `FOR` loops with a fractional or large range, of 133 | 76 | 123 | 131 | 131 |

The `FOR` row is without the fix in [[for-loop-with-a-float-start]]. With it, 4 bits gives 133.

**What is left:** from 2,097,152 up two amounts a cent apart are equal. The same goes for two halves
from 134,217,728 to 268,435,455. `23292.87-22665.82=627.05` is false, as in ROM BASIC. `(A-B)=0` is
exact.

**How to apply:** a randomised suite must not check the difference of two 2-decimal numbers with
`<>`. `binary.py` checks `+` and `-` to within 0.0001.

**Still to do for 1.2.2:** reword the known issue about near numbers in README.md, and put the change
in RELEASE-NOTES.md.

See [[for-loop-with-a-float-start]], [[one-line-loop-temporaries]] and [[blitz-x16-basic-conformance]].
