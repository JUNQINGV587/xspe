# src/sys/orbis: the Orbis OS family (PS4, PS5)

Package `SYS.ORBIS`. What the PlayStation 4 and the PlayStation 5 share:
their operating system (Orbis OS, a FreeBSD descendant) loads the same
SELF/ELF executables and PRX modules, binds imports by NID, and offers
the same kernel library (`libkernel`) to games. Both machines load this
area before their own (`XSPE_MACHINE_BASE sys/orbis` in their
`machine.cmake`, src/files.cmake).

What differs between the two machines is a build-time constant in the
machine's `params.lisp` (`XSPE_ORBIS_PARAMS`: `src/sys/ps4/params.lisp`),
loaded right after `package.lisp`: the SELF magics it accepts (`*self-magics*`, a list fixed at build time: the PS4 has `4F 15 3D 1D`) and the version, and the
guest address layout. Nothing here tests the machine at run time
(docs/design.md, "Zero cost").

| File | What |
|---|---|
| `files.cmake`, `package.lisp` | the area, `SYS.ORBIS` |
| `<machine>/params.lisp` | the machine's constants (not in this directory) |
| `nid.lisp` | NIDs (`orbis-nid`, SHA-1 of the name and a salt, as a 64-bit number), their eleven-character spelling, library and module ids, library name hashes |
| `self.lisp` | SELF (fake SELF: decrypted dumps) and ELF headers, where a program header's bytes are in the file |
| `module.lisp` | loading a module: segments (PT_LOAD, PT_SCE_RELRO), the dynamic section and dynamic library data copied after the image (the PS4's format) or read where the image has them (the PS5's: standard tags relative to the base, the `_1` library tags), TLS, process parameters, the module's import and export libraries |
| `link.lisp` | the export table (library hash + NID), relocations (x86-64 psABI types incl. TLS), imports bound to a loaded module (LLE), the HLE (`hle-resolve`), or an unknown import's thunk; late modules (`link-module`) |
| `cpu.lisp` | the x86 state, HLE thunks, calls into guest code, the main thread's stack and static TLS |
| `display.lisp` | the display: 16 scan-out buffers (address, VideoOut pixel format, tiling, size, pitch), the flip queue, vblanks every 1/60 s of the guest's clock, buffer labels at `+display-labels+`; how a buffer is laid out and shown is the machine's hook `display-show` (src/sys/ps4/display.lisp, src/sys/ps5/display.lisp) |
| `hle/` (its own area) | the HLE: `defhle`, the NID dispatch (`define-orbis-dispatch`), the libraries; detachable: the loader, the CPU, the memory map and the GPU call only its hooks (`hle-resolve`, `hle-call`, `hle-name`, `orbis-exit-thunk`), which do nothing without it |
| `hle/kernel.lisp` | libkernel: the kernel's memory range (one bump allocator in two parts for direct and flexible memory and the heap), the guest's clock (instructions at 1.6 GHz; the time-stamp and process time counters count them), files (`/app0` read-only; the save data mounts `/savedataN` and the user's `/data`, `ps4/data` below KIT_FS_ROOT, host directories written in place; a mount's directory opened to list, getdents's FreeBSD 9 records), `__tls_get_addr`, `sceKernelLoadStartModule` (once per module; the start runs as guest code, returning through `_kit_start_done`), `sceKernelDlsym` (`nid-of`, the NID of a name at run time) |
| `hle/posix.lisp` | libkernel's POSIX calls (open, read, write, mmap, rmdir, ftruncate, getdents, ioctl (ENOTTY), fcntl, _exit, cpuset_getaffinity (the six cores of a game), ... and their `_` system call wrappers: -1 and errno), the process's modules and parameters, debug exceptions |
| `hle/thread.lisp` | the threads: a deterministic scheduler on the one CPU (time slices, blocking calls made again when woken: `thread-block`, `thread-wake`), mutexes, condition variables, rwlocks, semaphores, event flags, TSD, once |
| `hle/libc.lisp` | the C library taking over the shipped `libc.prx`'s functions it defines: atexit and C++ guards, the heap (malloc, memalign, the mspaces, operator new), memory and string functions, formatted output |
| `hle/math.lisp` | `<math.h>`'s functions the game imports (libc.prx computes them on the x87 stack, not modelled): the exact ones with core's IEEE primitives, the transcendental ones the host's; `defhle-fp` (hle.lisp) takes float parameters and results in the xmm registers |
| `hle/services.lisp` | the system services a game initializes: UserService (user 1, its login event), AppContent, CommonDialog, Sysmodule (a game's own system modules, `sce_module/libSceNpToolkit.prx`..., load as guest code), SystemService, Ime (a keyboard that types nothing), DiscMap (no bitmap), signals and exception handlers (none delivered), Pad (host-pad-state), Move (none), AudioOut (paces the caller, plays nothing yet), Ajm (a context) |
| `hle/net.lisp` | libkernel's BSD sockets (`__sys_socketex`, bind, listen, accept, connect, getsockname, sendto, recvfrom, poll; read, write and close of a socket): descriptors of kernel.lisp's table on the network state (src/lib/net.lisp, the run's `--net`, the console's loopback by default), FreeBSD's numbers and errno; a call that would block waits for a change of the state |
| `hle/videoout.lisp` | libSceVideoOut: the main port, buffers, flips, flip and vblank events, statuses (the PS5's version 2 buffers are src/sys/ps5/hle/videoout.lisp's) |
| `hle/savedata.lisp` | save data: a directory `ps4/savedata/1/<title id>/<dirName>` below KIT_FS_ROOT mounted at `/savedataN`; the search; the save data dialog, answered at once |
| `boot.lisp` | a game: `eboot.bin`, then `sce_module/libc.prx` and `libSceFios2.prx` when shipped, linked; the HLE's state made fresh first (`hle-boot`: the network's) |

## The loader

`(orbis-load-game path len)` reads a game's directory in place (the
files are read whole into lib's staging area, one at a time; nothing is
copied to disk). It loads the executable as module 0 at its own
addresses or at `+module-base+`, then the modules the kernel loads before
the executable runs, links them, and says what it found:

```
orbis: module 0 eboot.bin at 00400000-0176C000 entry 004000A0 type FE10 tls 18
orbis: module 1 libc.prx at 01800000-01920000 entry 01800000 type FE18 tls 490
orbis: module 2 libSceFios2.prx at 01A00000-01B94000 entry 01A00000 type FE18 tls 40
orbis: 3 modules, 2632 exports; imports: 2722 from modules, 0 HLE, 614 unknown (543 functions)
```

**LLE or HLE.** The modules a game ships (`sce_module/*.prx`: its libc,
Fios2, ...; Unity's `Media/Modules/*.prx`) are part of the game and run
as guest code (LLE), as the console runs them; the system's modules
(libkernel, libSceVideoOut, libSceGnmDriver, ...) are not in a game, and
are HLE by NID. An import is bound to a loaded module's export first, so
a shipped module always wins over an HLE function of the same NID.
Reasons: the shipped modules are the game's own code (its libc is the
one it was built against, with its own allocator and stdio), they are
present wherever the game is, and they need nothing but the kernel's
HLE below them; HLE'ing them would replace game code with ours. The
system's modules are firmware, which no game carries and the kit never
reads (docs/design.md, "Firmware"). One exception, by decision: in hle mode
the HLE's C library (`hle/libc.lisp`) takes over the shipped `libc.prx`'s
functions it defines (`hle-patch-module`, boot.lisp's hook: each such
export begins with a jump to its HLE thunk, so the game's calls and
`libc.prx`'s own reach the same heap and string functions). The rest of
`libc.prx` (stdio over the kernel's files, the conversions, setjmp, the
math, Dinkumware's C++ library, whose objects the game's inline code lays
out) runs as guest code. In lle mode every shipped module loads as it is.

Modules start with their DT_INIT, or with none their entry
(`libSceFios2.prx` has none; shadPS4's `Module::Start` then calls the
image's base, where the entry is).

**Late modules.** A module loaded while the game runs is linked with
`link-module`: its exports, its relocations, and the imports of the
modules already loaded that it now provides (those still bound to an
unknown thunk are bound again).

## Sources

* shadPS4 [SHADPS4] (GPL-2.0-or-later): a reference for facts and
  behaviour only (the SELF and ELF structures of
  `src/core/loader/elf.h`, the module loading of `src/core/module.cpp`
  and `src/core/linker.cpp`); no code is translated from it.
* KytyPS5 [KYTYPS5] (GPL-2.0-only): facts only, the PS5's format of the
  dynamic section (`src/loader/elf.h`, `src/loader/runtimeLinker.cpp`);
  no code is translated from it.
