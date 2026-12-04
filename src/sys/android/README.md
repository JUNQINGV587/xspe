<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/android: Generic Android arm64 phone (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=android` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: any ARMv8-A AArch64 core
- OS: Android: the bionic libc and its linker, the ART runtime for Java/Kotlin code
- Graphics as guest APIs: Vulkan 1.3 and OpenGL ES 3.2 (the last GLES version; there is no 3.3)

## What xspe has for it

- `src/isa/a64` (AArch64 at EL0, the Switch's A57)
- `src/isa/jvm` and `src/sys/jvm` (a JVM, not ART/DEX)
- `src/isa/vk`: Vulkan described as an ISA (a host so far)

## What is missing, in order

1. HLE (the priority): an ELF loader for an APK's native libraries (lib/arm64-v8a) and bionic described as HLE (libc, libm, libdl, liblog, the linker's symbols)
2. Vulkan 1.3 as a guest API, passed to the host's Vulkan (future work)
3. OpenGL ES 3.2 as a guest API (future work)
4. The Java side: DEX and ART, or JNI only for native games (NativeActivity) at first
5. LLE is not a priority

## Quirks to keep in mind

- bionic's TLS layout and its slots (TPIDR_EL0), which Android's libraries read directly
- 64-bit `long`, LP64; the AAPCS64 calling convention for HLE hooks

## Inputs

- APKs (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
