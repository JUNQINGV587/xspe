# tools/xcc/libc

xcc's C library: the parts of the C library that run in user space, written
here in C and compiled by xcc into the program that calls them, as more files
of its one image (the maintainer's choice on #214: no host C library, no
`libc.a`; builds are unity builds). What needs the system (files, the clock,
memory pages, the end of the program) goes through the bitcode's `sys` call,
which each host's resolute answers (`tools/xcc/libc/sys.c`, `<xcc/sys.h>`).

Every file here is ours. Where exactness decides a result (the printing and
reading of floating numbers) the method is a published one, credited in
`docs/refs.md`; the mathematical functions are within the error the C
standard and IEEE 754 allow, not bit for bit another library's.

| File | What it gives |
| --- | --- |
| `string.c` | `<string.h>`: the `mem*` and `str*` functions, `strtok_r`, `memmem` |
| `ctype.c` | `<ctype.h>` in the "C" locale, the only one: ASCII |
| `stdlib.c` | `strtol` and its family (C23's `0b` too), `atoi`, `abs`, `qsort`, `bsearch`, `errno` |
| `malloc.c` | `malloc`, `free`, `calloc`, `realloc`: size classes in slabs of 64 KiB, no header on a small block |
| `sys.c` | the page source of `malloc` (the sys call map), `exit`, `_Exit`, `atexit`, `abort`, `getpid`, `getenv`, `clock_gettime` |
| `start.c` | a program's start: its arguments, `main`, `exit` (only a program with a `main` takes it) |
| `math.c` | the `<math.h>` functions ctil calls, within the error the file states |
| `stdio.c` | `<stdio.h>`: streams over the sys call's files, and the printf family, its floating conversions exact |
| `strtod.c` | `strtod`, `strtof`, `atof`, correctly rounded ([CLINGER90]) |

A program takes the library by naming its files with its own:
`xcc --bitcode prog.c tools/xcc/libc/*.c`. The declarations are xcc's
built-in headers (`tools/xcc/pp.c`).

## Choices

* `qsort` is stable and sorts in place: insertion sort on runs of 16, then
  merges by rotations (SymMerge, [SYMMERGE] in `docs/refs.md`), O(n log^2 n)
  comparisons and no memory. A stable sort's order is unique, so it is the
  order of any other stable sort (glibc's merge sort's) whatever the ties.
* `malloc` keeps no header on a block up to 2048 bytes: a slab of 64 KiB,
  aligned to its size, holds one size class and says which in its first 16
  bytes, so `free` finds the class from the address. It asks the page source
  `__xcc_pages` for slabs, never gives a small slab back, and serves a larger
  request with slabs of its own. A block is aligned as C asks for its size
  (8 bytes up to 8, 16 above). Why: ctil, the first program, makes about
  200,000 requests a run of its isel tests, 64% of them for 8 bytes or less,
  and frees a quarter (counted with an `LD_PRELOAD` counter on ctil built by
  gcc, 2026-12-07). One thread only, for now.
* `realloc(p, 0)`, which C23 leaves undefined, frees `p` and returns `NULL`,
  as glibc does.
* The printf family writes a double's exact value in base 10^9 (at most 767
  digits) and rounds it once, to nearest with ties to even, to the digits
  asked: every conversion is correctly rounded, so the text is glibc's.
  `%a` is exact too. `long double` has no value in the bitcode: `%Lf` writes
  `<long double>`.
* `strtod` and `strtof` start from the first 19 digits and step one unit at a
  time, comparing the exact value with the halfway point in big integers
  ([CLINGER90]); 800 digits and a 1 for any after them decide every case.

## Tests

`tests/xcc/libc.c` and `tests/xcc/malloc.c`, each lowered with the library and
run by the bitcode's interpreter, and built by the build's C compiler with
the host's C library: one golden file for both (`xcc_libc`, `xcc_malloc`).
`tests/xcc/printf.c` and `tests/xcc/strtod.c` the same way, against glibc;
`tests/xcc/math.c` checks each function within its bound of a table of
glibc's values.
`tests/xcc/sys.c` (`xcc_sys`) is lowered only: its calls go to the unix
resolute.

## Not done

* `scanf`, the rest of `<math.h>`, `pow`'s error for an exponent that is not
  an integer (it grows with |y log x|).
