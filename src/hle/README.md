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
| `lv2.lisp` | syscalls: process, tty, timebase frequency, memory |
| `thread.lisp` | the PPU thread table, the virtual clock, blocking and waking, the thread syscalls |
| `sync.lisp` | the LV2 object table; lwmutex, lwcond, mutex, cond, semaphore, rwlock, event flag |
| `event.lisp` | event queues and ports |
| `timer.lisp` | current time, `sys_timer_usleep`/`sleep`, timers |
| `prx4user.lisp` | sysPrxForUser: TLS, lwmutex, lwcond, spinlocks, threads, atexit, once, exit(spawn), libc bits |
| `sched.lisp` | the scheduler: `sched-run` |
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

## Threads and the scheduler

Every PPU thread is a slot of the thread table (`thread.lisp`): thread id
0x01000000 + slot, slot 0 the main thread. A slot holds the thread's
`ppu` struct (`*thr-cpu*`, an array of 64 embedded structs) and what LV2
knows about it, as parallel arrays: state (free, created, ready, waiting,
zombie), priority, entry OPD, arguments, stack, r13, join state, exit
value, and the wait record of a blocked thread. LV2 objects (`sync.lisp`)
share one table: kind, protocol, attribute and six words the kind names
with accessor macros; an id is `(tag << 24) | (slot + 1)` with LV2's tags
(0x85 mutex, 0x86 cond, 0x88 rwlock, 0x8D event queue, 0x0E event port,
0x95 lwmutex, 0x96 semaphore, 0x97 lwcond, 0x98 event flag, 0x11 timer).

**Blocking.** A body running in `*thr-current*` that must wait calls
`(sched-block slot kind obj timeout)` (and fills WARG0..2, its context)
and returns anything; the wrapper stores that in r3 and the call
completes, so the thread resumes after it. Whoever ends the wait calls
`(sched-wake slot result)`, which writes the real result to that thread's
r3 (an event receive also fills r4..r7) and makes it ready. Waiters are not
queued: waking scans the table for threads waiting on (kind, object) and
takes the first in protocol order (FIFO: blocking order; priority: lowest
LV2 priority number, then blocking order). Mutexes and lwmutexes are
handed over: unlocking with waiters makes the first one the owner, with
the lock count it asked for. A condition waiter that is signalled (or
times out) is requeued on its mutex without a deadline and gets its count
back with it. Priority inheritance is not modelled.

**Scheduling** (`sched.lisp`). `(sched-run boot max)` runs the process for
at most MAX instructions in all; `*sched-stop*` says why it stopped (the
loader's `run-` codes 0..6, plus 7 deadlock). The first call copies BOOT,
the ppu the loader prepared, into slot 0. One slice runs one ready thread
for up to `*sched-quantum*` (10000) instructions, and ends early when it
blocks, yields, exits, starts or wakes a thread of higher priority, or the
next deadline comes. The next thread is the ready one of highest priority,
least recently run among equals, but never the thread of the last slice
when another is ready: the best two ready threads share the time like the
Cell PPU's two hardware threads, lower ones wait as on LV2. HLE traps and
`sc` are dispatched by the run loop, as `ldr-run` does, to stop at missing
functions; calling `sched-run` again goes on. A thread's entry function
returns to the `sys_ppu_thread_exit` thunk, which runs the registered
atexit functions (tail calls back into itself), frees the TLS and exits.
Spinlocks give the slice up and re-run their thunk.

**Time.** The virtual clock (`clock-now`, microseconds) advances one
microsecond per `*clock-ipus*` (100) instructions run by any thread, and
jumps to the next deadline (a timed wait, a sleep, a timer) when no
thread is ready; with no deadline the run stops (deadlock, or exit when no
thread is left). `sys_time_get_system_time`, `sys_time_get_current_time`
(the host's Unix time at the reset + the clock), timeouts, sleeps and
timers all read it, so runs are deterministic. The PPU's `mftb` still
reads `host-timebase`, a separate clock.

**Host threads later.** The design keeps all per-thread state in the
thread's `ppu` and its slot, so threads could run on host threads with: a
lock around the HLE and the tables (or per-object locks) and wake-ups that
signal the sleeping host thread instead of flipping a state byte;
`sched-block` making the host thread wait (its body returning only once
woken) instead of returning at once; a clock that is real or kept in step
across threads (then runs are no longer deterministic); the PPU's
reservation (`lwarx`/`stwcx.`) and guest memory accesses made atomic
across host threads; and `*thr-current*`, `*sched-switch*` and the other
run-loop globals becoming thread-local.

## Coverage

Working: SHA-1/NIDs; dispatch, binding, trap; syscalls 1, 22, 41, 43-49,
52, 53, 56 (threads), 70-76 (timers), 82, 83, 85-87, 118, 132, 139 (event
flags), 90-94, 114 (semaphores), 95-99, 111, 112 (lwmutex, lwcond),
100-110 (mutex, cond), 120-127 (rwlock), 128-131, 133-138, 140 (event
queues and ports), 141, 142, 144, 145, 147 (time), 348, 349, 352, 403;
the scheduler; sysPrxForUser TLS, lwmutex, lwcond, spinlocks, thread
create/exit/get_id/once/atexit, process exit, exitspawn (ends the
process), system time, `_sys_memset/memcpy/strlen`; cellSysutil callbacks (delivered
by tail calls that re-enter the checker) and system params; cellSysmodule;
cellVideoOut state/resolution/configure; cellPad init/data/info2; cellGcmSys
init/config/display buffers/address-to-offset; cellFs
open/read/write/lseek/close/stat/fstat/mkdir with a sandboxed path check.

TODO: interrupt threads, the raw lwcond syscalls (113, 115, 116),
`_sys_lwmutex_unlock2`, priority inheritance, printf family, heap, PRX loading, RSX connection (flip,
FIFO, labels), directories in cellFs, SDATA, pad pressure/sensors from the
host, everything registered with `-todo`.
