<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/gbc: Nintendo Game Boy Color

The Game Boy's machine (src/sys/gb, `XSPE_MACHINE_BASE`) with the Color's model and its own hardware. A build
with `-DXSPE_MACHINE=gbc` runs it (`build-gbc/kit.gbc.gbsm83.hle`, docs/run.md); its options and its entry are the Game Boy's
(src/sys/gb/README.md), and `--boot-rom` takes the Color's 2304-byte image. A cartridge whose header sets bit 7 at
`$0143` runs in the Color's mode; any other in the Game Boy's mode on the Color's hardware.

<!-- modes -->
Modes: `hle`, `mle`, `lle` (the first is the default; `-DXSPE_MODE`), the Game Boy's.

## The areas

| File | What it holds |
|---|---|
| `model.lisp` | the model src/sys/gb is built for here (`+GB-COLOR+` 1, its `XSPE_GB_MODEL`) |
| `color.lisp` | KEY1 and the speed switch, VBK and SVBK, the palette registers, OPRI, HDMA; the hooks src/sys/gb leaves for the Color, defined again. The line with the map's attributes and the palettes is src/sys/gb/ppu.lisp's, by the model |

## The facts and where they come from

Pan Docs ([PANDOCS], docs/refs.md): "CGB Registers", "Palettes", "VRAM Banks", "LCDC.0", "Object Attributes",
"Drawing priority", "HDMA", "CPU speed switch", "Power Up Sequence". The bar is cgb-acid2 and the CGB sets of
mooneye-test-suite and blargg, through Amberlith's runner (`tools/autotests.py ... --model cgb`).

## Choices this description makes

- Without a boot ROM, a cartridge in the Game Boy's mode gets white, two greys and black ($7FFF, $5294, $294A,
  $0000) for its background and object palettes; the boot ROM would pick them from its table of games.
- HDMA's copy holds the CPU 8 M-cycles a block (16 in double speed), after the copy.
- The speed switch takes no time.

## What is not described yet

- The Color's power-on DIV and I/O values (mooneye's boot_div-cgb, boot_hwio-C, unused_hwio-C).
- The Color's sound differences (blargg's cgb_sound).
- The STAT and mode 0 timings that differ on the Color (mooneye's stat_lyc_onoff, intr_2_mode0_timing_sprites,
  vblank_stat_intr-C).
- Infrared ($FF56) and the PCM registers ($FF76, $FF77).

## Inputs

- Cartridge images (local only); the boot ROM is optional (local only). No game, ROM, BIOS, firmware or key goes
  into git; tests take them through `xspe_test_input` (`tests/input.cmake`) or are left out (docs/tests.md).
