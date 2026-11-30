# lisp-ps3
<p align="center">
  <img src="./dist/mascot.svg" alt="The lisp-ps3 mascot" width="200"><br>
  <b>The lisp-ps3 mascot</b>
</p>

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
| [docs/rec.md](docs/rec.md) | The PPU recompiler: x86-64 code from the isel plans, register map, trampolines, code cache |
| [docs/cost.md](docs/cost.md) | Cost models of the host ISAs (from ucas), chosen at build time |
| [docs/tests.md](docs/tests.md) | Tests, ECL as the reference, generated files |
| [.claude/skills/](.claude/skills/) | Claude Code skills for the RSX (`ps3-rsx`), the PPU (`ps3-ppc`) and LV2/HLE (`ps3-kernel`) |

Licence: GPL-3.0-or-later ([COPYING](COPYING)).
