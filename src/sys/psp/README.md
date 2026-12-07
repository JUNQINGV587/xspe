<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/psp: Sony PlayStation Portable

`XSPE_MACHINE=psp`. Package `SYS.PSP` (the machine, and its HLE in its own area) and `SYS.PSP.MAIN`
(the binary's entry). The PSP's CPU is the Allegrex, a model of `src/isa/mips` (`allegrex`, with its
FPU and its VFPU), recompiled on x86-64 (`src/rec/psp.lisp`, [docs/rec.md](../../../docs/rec.md)), interpreted
with `--interp` and on other hosts. The machine is a behaviour model of the console: its memory map, the
loader of its programs, the CPU's threads; the system's software (the kernel, the libraries a program
imports by NID) is high-level emulated in `hle/`. Work in progress: see "Status".

| File | What |
|---|---|
| `machine.cmake`, `files.cmake`, `package.lisp` | the machine: its guest, its mode (hle), its areas |
| `params.lisp` | the memory map (scratchpad, VRAM, RAM, the user partition, where a PRX is placed) and the clock |
| `bus.lisp` | the Allegrex's bus: the kernel and uncached address bits dropped, VRAM's mirrors, anything else a bus error; the 256-byte lines of RAM a recompiled block holds code of, unmarked by a store (the CPU's or the HLE's: `hle-write`) |
| `cpu.lisp` | the run loop: the CPU (`cpu-steps`, the recompiler's blocks where it has them) until an exception, a SYSCALL of an import to the HLE, a fault said; the vblank interrupt; the threads' contexts and the kernel's scheduler (each priority's ready queue), time from the instructions run |
| `loader.lisp` | an EBOOT.PBP's DATA.PSP, an ELF or a PRX placed and relocated, its module info, its imports bound to "jr ra; syscall N" stubs; an encrypted program (~PSP) refused |
| `main.lisp` | the binary: IMAGE a program, the run interface's hooks |
| `hle/hle.lisp` | `defphle`: a function by NID, its arguments in a0-a3 and t0-t3, its result in v0 (v1); `hle-wait` |
| `hle/kcore.lisp` | the kernel's waits (an object's FIFO or priority queue, timeouts and the time they leave, let go, rescheduled) its objects' table (UIDs never taken twice, names, attributes), and the cycles a call takes on the console beyond its instructions |
| `hle/sysmem.lisp` | the user partition's memory: blocks from either end of its free runs, given back and merged |
| `hle/thread.lisp` | the threads: create, start, exit, terminate, delete, delay, sleep and wakeups, waiting for one's end, suspend and resume, priorities and the ready queue, status |
| `hle/sema.lisp` | semaphores |
| `hle/eventflag.lisp` | event flags |
| `hle/mutex.lisp` | mutexes and lightweight mutexes (their state in the guest's work area); a thread that stops lets its mutexes go |
| `hle/mbx.lisp` | message boxes: their messages a ring of the guest's packets, walked as it is in memory |
| `hle/msgpipe.lisp` | message pipes: bytes from senders to receivers through a buffer or directly, each side's waiters in their order |
| `hle/fpl.lisp` | fixed-size memory pools |
| `hle/vpl.lisp` | variable-size memory pools, their header in the guest's memory as the console keeps it |
| `hle/tls.lisp` | thread-local storage pools: a block per thread, given back at its end |
| `hle/kernel.lisp` | the standard streams (stdout and stderr as the run's `tty:` lines), the exit, the caches, the interrupt enable, libc's time, the display's mode and frame buffer, the GE's eDRAM, system parameters, the test suites' emulator device |
| `hle/last.lisp` | the dispatch by NID; an import with no HLE said at its first call and counted |

<!-- modes -->
Modes: `hle` (the only one; `-DXSPE_MODE`).

## Running

    kit --headless --deterministic program.prx

IMAGE is an EBOOT.PBP, a PRX or an ELF. The guest's standard output is printed as `tty: ` lines.
Amberlith's `tools/autotests.py` runs pspautotests [PSPAUTOTESTS] this way (`--emulator "kit
--headless --deterministic {program}" --output-prefix "tty: "`), judging each program by what the
console printed for it.

The tests `psp_auto_*` (tests/sys/psp/tests.cmake) run the suite's 56 CPU and 164 thread programs the
same way in a PSP build given the suite (`-DXSPE_PSPAUTOTESTS_SUITE=ON` fetches the pinned one), each
against what a PSP printed; the ones this machine does not pass yet are listed there, each with where it
parts from the console.

Known failures of the CPU programs, each to stay until its cause is described:

- `cop0/eret`: a kernel-mode program; coprocessor 0 (Status, EPC, ERET) is refused.
- `lsu/cacheop`: the machine has no data cache, so an uncached read sees a cached store at once; on
  the console it sees memory as it was until the line is written back.
- `vfpu/prefix_unpack`, `vfpu/prefix_consume`: an unpack (VUC2I and its kin) whose S prefix swizzles a
  lane past its vector reads a zero here; the console replays a value the prefix unit made earlier, a
  rule the suite records without having found it ("recorded rather than understood").
- `vfpu/vbranch_hazard`: a BVT after MTVC to the CC sees the new value at once here; on the console it
  sees the old one for "more than two" instructions, "three is on the edge and varies, six is
  enough", the suite's own words for the console's variance.

## The test suites' emulator device

pspautotests' programs ask a device `emulator:` (or `kemulator:`) through `sceIoDevctl` whether they run
on an emulator, whether it has a display, and send it their output (`common/common.c`). The HLE answers:
an emulator, no display, the output as `tty:` lines. No console has the device; a program that does not
ask never meets it.

## Status

pspautotests' `cpu/` programs: 51 of 56 pass, the known failures above; `threads/`: 95 of 164, the kernel's
objects being described family by family (the known failures list them with their reasons). Not
described yet: files (`sceIoOpen` and the rest refuse), the GE, the display's picture, audio, the Media
Engine, some of the kernel's objects (alarms,
virtual timers, callbacks' notifications), the costs of the calls not described yet, interrupts and
exceptions to the program (coprocessor 0 is refused).
