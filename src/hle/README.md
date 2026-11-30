# src/hle - the HLE firmware

LV2 syscalls and the PRX libraries (sysPrxForUser, cellSysutil, sys_fs, ...)
written in Lisp. No firmware files are used. Function bodies are runtime
code (static subset, `docs/lisp.md`); the tables, NIDs and dispatchers are
built at compile time.

| File | Contents |
|---|---|
| `sha1.lisp` | SHA-1, compile time |
| `nid.lisp` | `compute-nid`, `(nid "name")`, the module/function/syscall tables |
| `abi.lisp` | calling convention, `defhle`, `deflv2`, `-todo` forms, import binding, guest memory and struct helpers |
| `error.lisp` | `CELL_E*` codes, `*hle-unimplemented-result*` |
| `hosts.lisp` | the `defhost`s (log, tty, time, exit, pad, files) with deterministic references |
| `alloc.lisp` | guest memory arenas (user memory, HLE objects, stacks) |
| `lv2.lisp` | syscalls: process, tty, time, memory, PPU threads, lwmutex |
| `prx4user.lisp` | sysPrxForUser: TLS, lwmutex, spinlocks, threads, exit, libc bits |
| `sysutil.lisp` | cellSysutil callbacks + system params, cellSysmodule |
| `vidout.lisp`, `pad.lisp`, `gcmsys.lisp`, `fs.lisp` | cellVideoOut, cellPad (sys_io), cellGcmSys, cellFs (sys_fs) |
| `dispatch.lisp` | generated `hle-call`, `hle-call-index`, `hle-resolve`, `hle-find-module`, `lv2-syscall`; `hle-reset`. Loads last. |

## ABI

64-bit PowerPC ELF, as the PS3 uses it: integer/pointer arguments in r3..r10,
then the parameter save area at r1 + 48 + 8i; float arguments in f1..f13,
counted separately; result in r3 (an s32 error code sign-extended) or f1;
return through LR; r2 TOC, r13 TLS. A function pointer is an OPD
`{entry, toc}`.

## Adding a function

```lisp
(defhle "sysPrxForUser" "sys_lwmutex_trylock" ((lwmutex u32))
  (lwmutex-take cpu lwmutex))            ; returns s32 by default

(defhle "sysPrxForUser" "sys_time_get_system_time" ()
  (:returns u64)                         ; s32 u32 s64 u64 f32 f64 void
  (host-time-usec 0))

(deflv2 403 "sys_tty_write" ((ch s32) (buf u32) (len u32) (pwritelen u32))
  ...)

(defhle-todo "cellGcmSys" "cellGcmSetFlipMode")  ; known, no body yet
;; an entry (nid "label") registers a NID whose name is unknown
(deflv2-todo (402 "sys_tty_read"))
```

The NID comes from the name; `(:nid #x...)` only for a function whose name
is unknown. `cpu` is the `ppu` struct; `(return-from hle v)` returns early.
Call another body with `(call-hle "mod" "name" cpu args...)` /
`(call-lv2 "name" cpu args...)`. Guest structs:
`(define-guest-struct name (:pack 4) (field type [count]) ...)` with
`guest-ref`, `guest-set`, `guest-offset`, `guest-sizeof`. Add the file to
`files.cmake` (before `dispatch.lisp`) and a check to `tests/hle/`.

## Binding imports

Function index k (definition order) has a thunk at `*hle-thunk-base*` + 8k
(the trap word `0x04000000 | k`, primary opcode 1, then `blr`) and an OPD at
`*hle-opd-base*` + 8k. `(hle-install-thunks)` writes them. The loader, for
each import stub (library name + FNID): `(hle-find-module name-ea len)`,
`(hle-resolve module nid)`, then stores `(hle-opd-address k)` in the stub's
slot; an unknown NID gets `(hle-bind-unknown module nid)`, which logs it
when called. The PPU executor runs `(hle-call-index cpu k)` on the trap word
(`hle-trap-index`); the function returns by NPC = LR. `sc` runs
`(lv2-syscall cpu)`.

Unknown NIDs and TODO functions log through `host-hle-log` and return
`*hle-unimplemented-result*` (CELL_OK by default); unknown syscalls return
CELL_ENOSYS.

## Coverage

Working: SHA-1/NIDs; dispatch, binding, trap; syscalls 1, 22, 41, 43, 44,
47, 48, 52, 53, 95, 96, 145, 147, 348, 349, 352, 403; sysPrxForUser TLS,
lwmutex (uncontended), spinlocks, thread create/exit/get_id, process exit,
system time, `_sys_memset/memcpy/strlen`; cellSysutil callbacks (delivered
by tail calls that re-enter the checker) and system params; cellSysmodule;
cellVideoOut state/resolution/configure; cellPad init/data/info2; cellGcmSys
(the RSX's driver: init, IO map, labels and reports, the command buffer
and its wrap, display buffers, flips and flip status, handlers, tiles,
z-cull; `gcm-service` runs the FIFO, see src/rsx/README.md); cellFs
open/read/write/lseek/close/stat/fstat/mkdir with a sandboxed path check.

TODO: a scheduler (blocking lwmutex, join, thread start, exit trampoline),
atexit handlers, printf family, heap, PRX loading, the scheduler calling
gcm-service / gcm-vblank / gcm-next-handler, directories in cellFs, SDATA, pad pressure/sensors from the
host, everything registered with `-todo`.
