# lisp-ps3

A PlayStation 3 emulator whose whole machine is written down as one large
behaviour description in Common Lisp (`src/`), and lowered to C99 at build
time by **ctil**, the Clisp TranspILer (`tools/ctil/`).

```sh
cmake -S . -B build -G Ninja && cmake --build build && ctest --test-dir build
```

## Contents

| Document | What it covers |
|---|---|
| [docs/design.md](docs/design.md) | Goals, decisions, repository layout |
| [docs/lisp.md](docs/lisp.md) | Writing the description: the static subset, the core vocabulary, ISAs |
| [docs/ctil.md](docs/ctil.md) | The transpiler: reader, evaluator, lowering, resolutes |
| [docs/isel.md](docs/isel.md) | Guest to host translation: PPU to x86-64, SPU to SPIR-V |
| [docs/tests.md](docs/tests.md) | Tests, ECL as the reference, generated files |

Licence: GPL-3.0-or-later ([COPYING](COPYING)).
