<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/gbsm83: the GBSM83 (the Game Boy's CPU)

Package `ISA.GBSM83`. The 8-bit CPU core of the Game Boy and Game Boy Color (in the LR35902 and its
successors), and of the Game Boy Advance's compatibility mode: registers A F B C D E H L, SP, PC, IME, an
8080/Z80-like instruction set of 256 opcodes and 256 more after the prefix `#xCB` [PANDOCS]. A guest of
the machines that will use it (`src/sys/gb`, `gbc`); its tests load it in every build (docs/isa.md).
The core is Sharp's SM83; its names here take the `gb` prefix, as `sm` names NVIDIA's ISAs (`sm53`, `sm86`,
`sm89`).

Its table is not written by hand: `tools/gbsm83gen` (C99, run only with `-DXSPE_REGEN=ON`) reads gbdev's
`Opcodes.json` [GBOPCODES] (pinned in `cpmfile.json` as `gb-opcodes`, SHA-512) and writes
`gen/opcodes.lisp`, which is committed. The table is CC0-1.0, a licence `CLAUDE.md` does not list for
code, so the generator takes only facts: each opcode's mnemonic, operands, bytes, cycles and flags. What
each mnemonic does is written in `sem.lisp` from Pan Docs [PANDOCS], once per mnemonic, and every one of
the 512 opcodes is made from its mnemonic and the table's operands.

| File | What |
|---|---|
| `state.lisp` | `defisa gbsm83` and `gbsm83cb`, the state, its registers and flags, control flow, the bus memory |
| `bus.lisp` | the machine's interface (below), defined over the core's flat memory for the tests |
| `defgbsm83.lisp` | `defgbsm83op`, `defgbsm83cb` (the generated table), how an operand is read and written, pairs, the stack |
| `gen/opcodes.lisp` | the 512 entries (generated) |
| `sem.lisp` | each mnemonic's semantics (`sem-form`), every opcode made (`define-gbsm83-opcodes`) |
| `exec.lisp` | the executors and decoder, the step (requests, HALT, the HALT bug, EI's delay), run, reset |

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build --target gbsm83-regen`; the test
`gbsm83_regen` (REGEN mode) requires an identical file.

## The machine's interface

The GBSM83 makes one bus access, or one internal cycle, in each M-cycle (4 T-cycles), and the description
calls the machine once for each, in the hardware's order, so the machine steps its devices there. The
functions are declared `notinline`; a machine defines them again:

| Function | When |
|---|---|
| `(gbsm83-bus-read8 a)` | a read of the byte at A (an opcode, an operand, data) |
| `(gbsm83-bus-write8 a v)` | a write of V at A |
| `(gbsm83-bus-idle)` | an internal M-cycle: 16-bit INC, DEC and ADD, LD SP,HL, a taken JR or JP, before a push (PUSH, CALL, RST), after a pop (RET, RETI), RET cc's condition, ADD SP,e8 (two), LD HL,SP+e8 |
| `(gbsm83-irq-pending)` | IE and IF's low five bits: the requests enabled and raised; no bus cycle |
| `(gbsm83-irq-ack n)` | the CPU takes request N (0 VBlank, 1 LCD, 2 timer, 3 serial, 4 joypad): the machine clears IF's bit |
| `(gbsm83-stop cpu)` | STOP ran (its two bytes read): the machine decides what follows; here it halts |

`gbsm83-step` runs one instruction, or serves one request, or spends one M-cycle halted or locked:

* **Requests.** With IME set and a request pending, the step serves one: IME cleared, two internal M-cycles,
  PC's high byte pushed, then the lowest request of IE and IF chosen (PC at `#x40 + 8n`, `gbsm83-irq-ack n`),
  PC's low byte pushed, one more internal M-cycle; 20 cycles. The choice comes between the pushes
  [MOONEYE] (`acceptance/interrupts/ie_push`): a high byte pushed to IE (`#xFFFF`) that leaves no request
  cancels the dispatch (PC `#x0000`, IF as it was), one that clears the lowest lets the next be served, and
  a low byte pushed to IE is too late to change it.
* **HALT** halts (`gbsm83-halt` 1) until a request is pending, served or not by IME. With IME clear and a
  request already pending it does not halt, and the next byte is read twice (the HALT bug).
* **EI** sets IME after the instruction that follows it, and an EI while that countdown runs does not
  restart it (a run of EIs sets IME after the second [MOONEYE] `acceptance/ei_sequence`); **DI** clears it
  at once; **RETI** sets it at once.
* **STOP** reads its second byte and calls `gbsm83-stop`. The Game Boy Color's double speed is the
  machine's alone: its devices take 2 of their T-cycles in an M-cycle instead of 4, and its `gbsm83-stop`
  makes the switch when KEY1 asks for it.
* An **illegal opcode** (`#xD3` `#xDB` `#xDD` `#xE3` `#xE4` `#xEB` `#xEC` `#xED` `#xF4` `#xFC` `#xFD`)
  locks the CPU up (`gbsm83-locked`), as the hardware does.

`gbsm83-run cpu max` steps up to MAX times; `gbsm83-reset cpu pc` starts at PC with nothing pending.
`gbsm83-cycles` counts the T-cycles the table gives each instruction; a machine counts its own in the bus
functions.

## Checked against SingleStepTests

`gbsm83_sst` (with `XSPE_SST_GBSM83_DIR`, or `-DXSPE_GBSM83_SST=ON` to fetch it) runs 4 sampled cases of each
of SingleStepTests' 500 instructions [SSTGBSM83], evaluated and lowered to C, and compares the registers,
the memory, the cycles and each M-cycle's bus access (its kind, address and value) with the case's. All
of its 1996 cases agree, and so do all of the set's 500,000 (499,000 compared, STOP's 1,000 left out),
evaluated in 50 parts of 10 opcodes (`sst.c` with N 1000, stride 1; one part lowered to C as well). Two
differences are
the set's model, not the CPU's: HALT's cycles (the set counts the halted M-cycles, the machine does here)
and STOP (one byte in the set, two in gbdev's table), whose cases are left out.
