---
name: one-line-loop-temporaries
description: "FIXED in runtime build 135, for 1.2.2: a FOR or GP.DO loop on one line never gave its temporary strings back, so it hung or overwrote the arrays"
metadata:
  type: project
---

The runtime gives the temporary strings back at `new.line`, at `NEXT` and `GP.LOOP` when they loop
back, and in `StringConcrete`. Up to build 134 `NEXT` and `GP.LOOP` did not, so a loop on one line
walked its temporaries down through free memory into the arrays and the program. `StringAllocTemp`
has no lower bound.

`NEXT` and `GP.LOOP` are the only jumps into the middle of a line. A `GOTO`, a `GOSUB` and an
`IF ... THEN line` land on the `new.line` of their target.

**How to apply:** a new loop keyword that can sit on one line needs `.resetStringSystem` where it
jumps back. Inside a `GP.FN` body the reset is safe, because `.fnsave` has moved the base below the
caller's temporaries.

See [[string-heap-scavenger]] and [[release-1-2-2-progress]].
