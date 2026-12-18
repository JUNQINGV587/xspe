<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/android/arm64: Android arm64 (AArch64 HLE & SoC LLE)

The Android arm64 target (`-DXSPE_MACHINE=android/arm64`, short alias `-DXSPE_MACHINE=arm64`)
supports two modes:

- **`hle` (default):** `src/isa/a64` (`el0` model) composed declaratively with the ISA-parametric
  Android OS/HLE layer in [src/os/android](../../../os/android/README.md) (`XSPE_MACHINE_OS=android`).
- **`lle` (`-DXSPE_MODE=lle`):** `src/isa/a64` (`a57` model, EL0–EL3 + 4 KiB stage-1 MMU + ARM
  Generic Timer) wired onto shared [src/dev/irq/gic](../../../dev/irq/gic/gic.lisp) and the scoped
  SoC device map in `src/sys/android/arm64/lle/soc.lisp`.

See [src/sys/android/README.md](../README.md) for the Android family overview.

## What is described

- **Board CPU & clocks (`sched.lisp`, `loop.lisp`):** AArch64 EL0 (`el0` in HLE) or EL0–EL3 (`a57`
  in LLE), 3.105 GHz prime-cluster clock, 19.2 MHz generic timer (`CNTPCT_EL0` via `a64-counter`),
  60 Hz VSync event, and `lib:run-until-frame-end` frame stepping.
- **AArch64 ABI adapters (`abi.lisp`):** Maps Linux AArch64 `SVC #0` (`X8` syscall number,
  `X0`–`X3` arguments, `X0` result) and AAPCS64 bionic/JNI/Vulkan/GLES HLE thunks (`SVC #<id>; RET`)
  onto `:os.android`, configures `EM_AARCH64` / `R_AARCH64_*` ELF64 relocation parameters, and
  writes `"aarch64"` in `uname`.
- **Shared OS/HLE layer ([src/os/android](../../../os/android/README.md)):** 39-bit wide virtual
  address space, AOSP bionic `TPIDR_EL0` TLS slot layout, `brk`/`mmap`/`malloc` allocators,
  ELF64 `ET_EXEC`/`ET_DYN` dynamic loader with `DT_NEEDED` dependency loading, APK/ZIP archive
  extraction and VFS mounting, host-backed guest VFS syscalls, DEX/Dalvik bytecode executor &
  `JavaVM`/`JNIEnv` bridge, guest Vulkan 1.3 and EGL 1.5 / OpenGL ES 3.2 forwarding, and linear
  `RGBA8888`/`RGB565` display surface scan-out.
- **Scoped SoC LLE mode (`lle/soc.lisp`, `-DXSPE_MODE=lle`):** ARMv8-A EL3–EL1 boot and exception
  routing, 4 KiB stage-1 MMU over `a64-bus-*`, GICv2 distributor (`0x0800_0000`) & CPU interface
  (`0x0801_0000`) via `src/dev/irq/gic`, ARM Generic Timer PPI routing (26/27/29/30), PL011 UART0
  (`0x0900_0000`), SoC power/framebuffer control (`0x0901_0000`), 1 GiB DRAM (`0x4000_0000`), and
  Linux ARM64 `Image` (`ARM\x64`) + minimal FDT v17 (`0x4800_0000`) or raw EL3 firmware boot.

## Options

The options of every machine are in
[docs/run.md](../../../../docs/run.md#options-of-every-machine). This page has
the machine's own.

<!-- modes -->
Modes: `hle` (the default), `lle` (`-DXSPE_MODE`).

<!-- options -->
| Option | Default | |
|---|---|---|
| `--frame-hash N` | 0: never | print a hash of the display surface every N frames |
| `--vfs-root DIR` | none | host directory backing the guest filesystem |
| `--apk FILE` | none | mount an APK/ZIP archive for guest VFS assets and DT_NEEDED libraries |

## What is not described yet

- Commercial vendor SoC peripheral chains (Snapdragon 865 / Adreno 650 / Exynos proprietary bootloaders)
- Multi-core SMP scheduling and EL2 stage-2 virtualization in LLE mode

## Building and testing

```sh
cmake -B build-android -G Ninja -DXSPE_MACHINE=android/arm64 -DXSPE_ENABLE_TESTING=ON
cmake --build build-android --target kit
ctest --test-dir build-android -R '^(android_|lower_android_|os_android_)' --output-on-failure
```

## References

Cited in [docs/refs.md](../../../../docs/refs.md#android-arm64-hle-srcosandroid-srcsysandroidarm64)
(`[BIONIC-TLS]`, `[LINUX-A64-ABI]`, `[AAELF64]`, `[AAPCS64]`).
