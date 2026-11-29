# lisp-ps3

A PlayStation 3 emulator whose whole machine (Cell PPU/SPU, RSX, LV2, the HLE
firmware) is described in Common Lisp and lowered to C99 at build time by
`lpc`, a transpiler written in C99. See `docs/design.md`.

```sh
cmake -S . -B build -G Ninja
cmake --build build
ctest --test-dir build
```

Licence: GPL-3.0-or-later (`COPYING`).
