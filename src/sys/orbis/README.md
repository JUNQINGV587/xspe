# src/sys/orbis: the Orbis OS family (PS4, PS5)

Package `SYS.ORBIS`. What the PlayStation 4 and the PlayStation 5 share:
their operating system (Orbis OS, a FreeBSD descendant) loads the same
SELF/ELF executables and PRX modules, binds imports by NID, and offers
the same kernel library (`libkernel`) to games. Both machines load this
area before their own (`XSPE_MACHINE_BASE sys/orbis` in their
`machine.cmake`, src/files.cmake).

What differs between the two machines is a build-time constant in the
machine's `params.lisp` (`XSPE_ORBIS_PARAMS`: `src/sys/ps4/params.lisp`),
loaded right after `package.lisp`: the SELF magic and version, and the
guest address layout. Nothing here tests the machine at run time
(docs/design.md, "Zero cost").

| File | What |
|---|---|
| `files.cmake`, `package.lisp` | the area, `SYS.ORBIS` |
| `<machine>/params.lisp` | the machine's constants (not in this directory) |

## Sources

* shadPS4 [SHADPS4] (GPL-2.0-or-later): a reference for facts and
  behaviour only (the SELF and ELF structures of
  `src/core/loader/elf.h`, the module loading of `src/core/module.cpp`
  and `src/core/linker.cpp`); no code is translated from it.
