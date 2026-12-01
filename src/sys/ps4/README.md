# src/sys/ps4: the PlayStation 4

`XSPE_MACHINE=ps4`. Packages `SYS.PS4` (the machine) and `SYS.PS4.MAIN`
(the binary's entry), on top of the Orbis family's shared area
(`SYS.ORBIS`, src/sys/orbis/README.md), which the build loads first
(`XSPE_MACHINE_BASE`).

Guests: `x86` (the APU's eight Jaguar cores: x86-64, src/isa/x86 in its
guest role). The binary interprets them (`XSPE_MACHINE_INTERP`): there is
no x86 -> x86 pair yet, and guest code is never run natively.

| File | What |
|---|---|
| `machine.cmake`, `files.cmake` | the guests, the shared area, the entry |
| `params.lisp` | the PS4's constants for src/sys/orbis: SELF magic and version, the address layout |
| `package.lisp` | `SYS.PS4` |
| `main.lisp` | the binary's entry (docs/run.md) |

## The address space

The core's guest memory is a flat 4 GiB (src/core/mem.lisp); the PS4's
user space is larger, but everything the loader and the kernel HLE hand
out lies below 2^32 (`params.lisp` has the layout), so the guest's
64-bit pointers have zero upper halves.

## The game

Tests and runs read a game in place, from its directory (an extracted
package: `eboot.bin`, `sce_module/`, `sce_sys/`, the game's data). No
game content is in the tree (docs/design.md, "Game content").
