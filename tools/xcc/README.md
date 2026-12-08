# xcc

C source to the C bitcode of `src/isa/cbc`. It lets a test build its program
with no toolchain for the guest. It is not in a default build: configure with
`-DXSPE_BUILD_XCC=ON`. The binary is `xcc`.

```
xcc [-t TARGET] --tree FILE.c    the tree, a node a line, no handles
xcc [-t TARGET] --bitcode FILE.c...   the bitcode, a word a line (below)
xcc [-t TARGET] --lisp -o OUT FILE.c...   the same as a Lisp file for tests
xcc [-t TARGET] --exe OUT FILE.c...   a program the kit of XSPE_MACHINE=cbc runs
xcc --targets                    the targets it knows
```

`-D NAME[=VALUE]` and `-I DIR` are a C compiler's. Several files are one
program, one image: a name with external linkage in one file stands for its
one definition in another (two definitions are refused, with both files),
and a `static` name is each file's own. `-k` lowers every function and
object it can, says each one it refuses and every name that no file
defines, and writes no words: what a program still needs of xcc.

`#line N "name"` and a preprocessor's line marker (`# N "name"`) set what
`__LINE__` and `__FILE__` give from there on; messages keep the file's own
lines.

## What is here

| File | What it does |
| --- | --- |
| `pp.c` | The preprocessor and the lexer: macros, conditions, `#include` of the user's files, and built-in texts for the standard headers |
| `parse.c` | The parser and the type checker: the tree, each expression with its C type, constants folded where C wants a constant |
| `lower.c` | The tree to the bitcode of `src/isa/cbc`: words, then the data |
| `util.c` | Memory, string buffers, interned names, and the targets |
| `main.c` | The command line |

The preprocessor and the parser come from ucas's cfront ([UCAS-CFRONT] in
`docs/refs.md`), without the parts that rewrite C into C.

## Data

Each table is a structure of arrays (`cc.h`): the tokens, the types and their
fields, the tree and its child lists, the symbols. A handle is a `uint32_t`
index into its table. Handle 0 is no handle in every table: entry 0 of each
table is reserved, so a zeroed field holds nothing.

## Targets

The C standard leaves the sizes of the types, their alignment, the sign of
`char` and the byte order to the implementation. `struct cc_target` holds them,
and `-t` chooses one at run time. The built-in `<stdint.h>`, `<stddef.h>` and
`<limits.h>` are written with macros that the target defines (`__INT64_TYPE__`,
`__SIZE_TYPE__`, `__LONG_MAX__`, as GCC names them), so one text serves all
targets.

| Target | Data model | `char` | `long double` |
| --- | --- | --- | --- |
| `x86_64-sysv` | LP64 | signed | 16 bytes |
| `aarch64-aapcs` | LP64 | unsigned | 16 bytes |
| `mipsel-o32` | ILP32, `long long` and `double` aligned to 8 | signed | 8 bytes |
| `arm-aapcs` | ILP32, `long long` and `double` aligned to 8 | unsigned | 8 bytes |

`tests/xcc` holds what each target gives for `layout.c`. The sizes, the
alignment and the sign of `char` of `x86_64-sysv` and `mipsel-o32` agree with
GCC 15.2 for those targets on the same file. Those of `aarch64-aapcs` and
`arm-aapcs` are from memory of their ABI documents *(unverified)*.

## The lowering

`xcc --bitcode FILE.c` prints the words, one a line, with its address and
its mnemonic, then the data and the names that are not `static`.
`xcc --lisp -o OUT FILE.c` writes the same words as a Lisp file for the
tests of `src/isa/cbc`; with `--image BIN` the words go to the file BIN, 8
bytes each, little-endian, and the Lisp file names it (a large program:
`tests/xcc/runfile.lisp` reads it at run time). `--base` gives the address
of the first word (`0x10000`). The image is the code, then the data.

`xcc --exe OUT FILE.c...` writes a program for the C bitcode's machine
(`src/sys/cbc`, `kit [options] OUT [-- ARGS]`): fourteen 64-bit little-endian
words, the magic `CBCEXE04`, the base, the entry, the number of words, the
flags (bit 0, `--native`: the native memory mode of an ahead-of-time image,
C's own, not the bitcode's; 0 unless asked), the size of the TLS block and
the address and size of its initial values (below), the bytes after the words
that start as zeros, the host table's address and its number of entries
(`--native`, "Calls of the host"), the number of code words, the place in the
file of the symbol table and its number of entries, then the words, then the
symbol table, which is not loaded: for each name that is not static its
value, its flags (bit 0 a function), its length, its signature's length (a
function's, in the host table's letters, 0 for one they cannot say), then
its bytes and the signature's, each to a multiple of 8 (what an ahead-of-time
object exports, with a thunk by the signature). An object with static storage that nothing
initialises has its place in those zeroed bytes, from a 64-byte boundary after
the words: the image holds their size, not their zeros (an object aligned to
more than 64 bytes there is refused). The entry is `__xcc_start` (`libc/start.c`, which calls
`main` and `exit`), so the files must hold it; without it the program is
refused, but with `--native`, where the entry is then 0: an image the host
enters through its functions ("Ahead of time"). `--exe` takes no `--tree`,
`--lisp`, `--image` or `-o`.

The convention is `lower.c`'s. The ISA knows only `r254`.

| Register | Use |
| --- | --- |
| `r0` to `r7` | The first eight named arguments. `r0` also holds the result. Each is zero-extended from the width of its C type. |
| `r8` | Where the caller wants a struct or union result: the callee copies it there and returns this address in `r0`. |
| `r9` | The address of the arguments that are not in registers: the named ones after the eighth, then the variable ones, in an area of the caller's frame. |
| `r16` to `r79` | The values of the expression that is worked out: the value at depth d is in r(16 + d). A call keeps the values below its depth in the frame. |
| `r252` | The thread pointer: the host sets it in each thread, and no instruction writes it |
| `r253` | In a frame above 32752 bytes, each place's offset, added to `r255` (a big frame's words are the same in every pass of the lowering: the offset in `li` and `lih`, then `add`) |
| `r254` | The return address |
| `r255` | The stack pointer. A frame is a multiple of 16 bytes: the return address, the kept values, then each parameter and local object. |

A scalar parameter or local object whose address is not taken can live in
a register, `r80` to `r251`, for as long as it is live. The analysis is in
`lower.c`, "objects in registers":

- Each node of a function has a position, in the order in which the code
  works the expressions out. An object is live from its declaration to its
  last use. A use in a loop keeps an object that is declared before the loop
  live to the loop's end. A `goto` back to a label is such a loop: what is
  used after the label and declared before it stays live to the `goto`.
- A use counts 8 times more for each loop around it. A call in the live
  range costs a store and a load with the same weight: the callee has the
  same registers, and the caller keeps what is live in the frame.
- The objects with the largest gain get registers first. Two objects share
  a register when their live ranges do not meet. An object with no gain
  stays in the frame, as does each array, struct and object whose address is
  taken.

An operator reads an object's register directly where that is safe. Other
expressions still copy the value to an expression register first.
`--frame` keeps each object in the frame.

A conversion is `zext` (to a narrower type) or `sext` (from a signed type to
a wider one). A value of type `bool` is 0 or 1 in 8 bits.

A `float` or `double` is its bits, binary32 or binary64 (`FLT_EVAL_METHOD` 0),
worked on with the bitcode's floating instructions. An integer becomes a
float from its value at 64 bits (`itof`, `utof`), a float an integer at 64
bits toward zero (`ftoi`, `ftou`) and then the type's low bits. Unary minus
flips the sign bit, and a float is true where it is not equal to zero (a NaN
is). A `float` argument with no parameter's type is passed as a `double`.
A static object's floating initialiser is worked out when xcc runs, rounded
at each step as the program would round it.

A struct or union is a value by its address. An argument of such a type is
the address of a copy that the callee owns (the caller makes it, unless the
argument is a call's result or a compound literal, which are copies
already), and the parameter's slot holds that address. A copy above 128
bytes is a loop, below it the widest loads and stores that the type's
alignment allows.

A call of `__xcc_sys(K, ...)` (`<xcc/sys.h>`, for xcc's C library) is the
bitcode's `sys K`: K a constant, the other arguments in `r0` to `r5`, the
values below the call kept as across a call. `__xcc_sqrt(x)` is `fsqrt64`.
`setjmp(b)`, which no file defines, keeps in `b` the stack pointer and the
address of the code after it, the values a call keeps kept in the frame;
`longjmp(b, v)` puts the stack pointer back and goes there with `v` (1 for
0). Objects in registers come back as they were at the `setjmp`.

`<math.h>`'s `isgreater` ... `isunordered` are `__builtin_isgreater` ...
`__builtin_isunordered`: each operand worked out once, both in the type of
their usual arithmetic conversions, then the floating comparisons, which
raise nothing; an integer pair is refused. `__builtin_bswap16`, `32` and `64`
swap ever wider halves with shifts and masks (the bitcode has no byte swap).

GCC's `__atomic` built-ins are the bitcode's atomic instructions
(`src/isa/cbc`), on an integer or a pointer of 1 to 8 bytes, the memory
order a constant that the operation takes (`__ATOMIC_RELAXED` 0 to
`__ATOMIC_SEQ_CST` 5):

| Built-in | Words |
| --- | --- |
| `__atomic_load_n`, `__atomic_load` | `ld` when relaxed, else `lda` |
| `__atomic_store_n`, `__atomic_store` | `st` when relaxed, `stl` when release, `stl` then `fence` when seq_cst |
| `__atomic_exchange_n`, `__atomic_exchange` | `amoxchg` |
| `__atomic_fetch_OP`, `__atomic_OP_fetch` | `amoadd`, `amoand`, `amoor`, `amoxor`; sub the `amoadd` of the negation; nand a `cas` loop |
| `__atomic_compare_exchange_n`, `__atomic_compare_exchange` | the expected value loaded, `cas`, stored back when it failed; a weak one is the strong one |
| `__atomic_thread_fence`, `__atomic_signal_fence` | `fence` above relaxed, nothing for relaxed |
| `__atomic_test_and_set`, `__atomic_clear` | `amoxchg8` with 1; a store of 0 |
| `__atomic_always_lock_free`, `__atomic_is_lock_free` | 1 for 1, 2, 4 or 8 bytes |

The `amo*` and `cas` are sequentially consistent whatever order is asked.

An object declared `_Thread_local`, `thread_local` or `__thread` is each
thread's own: its address is `r252` plus its place in the thread's block.
The block holds the objects with an initialiser, then the others; the image
ends with the first ones' initial values, which a new thread's block starts
from, the rest zero (`--bitcode` says the block's size, its alignment and
where the values are). Such an object's address is no constant, so no static
initialiser holds it.

A function with `__attribute__((constructor))` or `constructor(N)` is a
constructor. xcc defines `__xcc_ctors`, an array of their addresses in the
order a program's start calls them (a lower N first, those without one
last, then in the order of the files and of their definitions), ended by a
null pointer. An attribute that changes nothing a correct program computes
(`always_inline`, `unused`, `noreturn`, `format` ...; `attr_kept` in
`parse.c`) is accepted; any other is refused with its name. An `asm`
statement with an empty template and no operands is no instruction; any
other `asm` is refused.

In the area that `r9` points to, each named argument after the eighth takes
8 bytes, as its register would; each variable argument takes its size
rounded up to 8 bytes, a struct or union its bytes. `<stdarg.h>`'s `va_list`
is a `char *` into that area, and `va_arg(ap, T)` reads a `T` and steps past
its slot.

An initialiser of a static object is an integer constant or an address
constant: of a string, an object, a member, an element or a function, plus or
minus a constant.

A designator (`.member`, `[index]`, nested) places the element it starts,
and the next ones follow it; each element has the type of what it
initialises. An element without braces for an array, struct or union (`= {0}`
for a struct whose first member is an array) initialises its first scalar,
and the elements after it the next ones, leaving the aggregate once all of
it is given (braces left out, [C23] 6.7.11).

`lower.c` refuses, with a message that names the function and the reason:
`long double`, bit-fields, a string literal with a prefix (`L""`), a
function or object that no file defines, an offset past 16 bits from a register other than the stack
pointer, and a big-endian target.

## Calls of the host

With `--native` (an ahead-of-time image, or a `--bitcode` listing of what it
would hold), a call of a function that no file defines is the bitcode's
`hcall K` (`src/isa/cbc/sys.lisp`): K is the function's entry in the image's
host table, in the order of the first calls. The header gives the table's
address and its number of entries; each entry is three words, the address of
the name, the address of the signature and 0. The signature is the result's
class, a colon, then each argument's: `i` an integer or a pointer of up to 8
bytes, `f` a float, `d` a double, `v` no result; a result narrower than 8
bytes says its width and sign, as SysV leaves the bits above it unset and
the caller extends it: `b` and `B` a signed and unsigned byte, `h` and `H`
two bytes, `w` and `W` four (`int host_put(const char *, int)` is `w:ii`). An ahead-of-time object calls the function by the SysV
convention from it. A function called with two signatures is refused by name,
with both; so are a variable argument list, more than 8 arguments, and a
struct in or out. An object that no file defines is the host's too: its entry's
signature is `*` and its third word its address, which an ahead-of-time
object's link fills; the code reads the address there. A thread-local one is
refused by name (each host thread has its own), and so is a static object's
initialiser that takes one's address. The machine of `src/sys/cbc` calls no host function: it
refuses an image with a host table. Without `--native` such a call is refused
as a name no file defines.

A static function that nothing reaches, from the functions with linkage,
the constructors and the initialisers through the names their tokens hold,
is not lowered: a name only it uses need not be defined (the inline
functions of a header that a unit never calls).

## Ahead of time

`tools/cbcaot` (built with `-DXSPE_BUILD_XCC=ON`, on x86-64 with the unix
resolute) runs an `--native --exe` image as a binary of its own: `cbcaot
IMAGE > OBJECT` translates every block of the image with the recompiler's
cbc pair (`src/rec/aot.lisp`) into an ELF object, and the object links with
the runtime, `libcbcaot_rt.a`, by the system's C compiler (`cc OBJECT
libcbcaot_rt.a -lm -pthread`). A block starts at the entry, at each function
the symbol table names, at each direct branch's or call's target and return,
and at each address of a code word that a `li` or a data word holds; the
runtime interprets one instruction where no block starts. The image's words
are mapped at their base, an address being the host's own (the native
memory mode); the stack, the TLS block and the pages `map` gives come from
the host. The instructions without a plan (division, the floating ones, sys)
call the interpreter's step; an `hcall` calls its host function by SysV.
`xcc_<name>_aot` runs each test program this way.

## Not done

- Each item that the lowering refuses. Liveness is by position in the text,
  not by the flow of control, and most expressions do not yet use an object's
  register as an operand.
- Inline assembly, which the bitcode will carry with its operands, and
  `tools/as`.
- The layout of bit-fields is the System V x86-64 one for all targets.
- The built-in headers other than the three above still have LP64 types
  (`time_t`, `off_t`).
