# Vulkan command prices on the RX 9070 XT with RADV (GFX1201, 2026-12-05)

Measured with `tools/vkcost` of xspe (`run.sh`; its README.md gives the method). These are the first numbers for an
RDNA4 card. No cost model takes them yet, and `gpus.lisp` has no device row for the 9070 XT. `fits.csv` gives each
command as `cost = A + B1*C1 + ...` with standard errors, and `prices.csv` gives the price of each case.

## Machine

| | |
|---|---|
| GPU | AMD Radeon RX 9070 XT (RADV GFX1201), vendorID 0x1002, deviceID 0x7550, revision 0xc0, discrete, Vulkan 1.4.363 |
| Driver | radv Mesa 26.3.1-arch3.5 (driverVersion 0x06803001), driver-id radv |
| OS | Linux 7.3.7-2-cachyos x86_64 (CachyOS) |
| CPU | AMD Ryzen 9 9950X3D |
| vkcost | main at 15cede6d, version 3, case set 2 (fingerprint 6ff8ed89c8539916), Release build |
| Timestamps | timestampPeriod 10 ns |

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 22:04 to 22:38 UTC, about 410 s each | desktop open, no compiler and no other GPU work | these prices |

A script started the runs only after no `cc1` or `cc1plus` had run for 2 minutes. It counted the compilers again at
the start of each seed, and each count was 0. An earlier set of runs, made with a vkcost from before #281, is left
out. That build wrote no `driver-id:` line, and main changed how a sweep keeps its submit short.

## Clocks

`clocks.csv` reads the amdgpu files every 250 ms. On this card, the samples do not show the load. The shader clock
reads 600 MHz in 7877 of 7883 samples and 2200 MHz in the rest. The load reads 0% in all but 3 samples, and the power
reads 0.1 W. The edge temperature stays from 47 to 50 C. Each measured batch is short, so the samplers probably miss
the time when the clocks go up. Read the clock columns of this card with care. The clocks were not locked.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **RADV merges barriers that come one after another.** At N=4096, each `vkCmdPipelineBarrier` and
  `vkCmdPipelineBarrier2` costs 0.1 to 0.2 ns, for images, buffers and memory, with sync1 and sync2 the same. Alone
  (N=1), one barrier costs 200 to 720 ns. Their CPU record costs 26 to 51 ns for one barrier, and 174 ns for 16 buffer
  barriers in one call.
* **Events cost what barriers do not.** A set+wait costs 981 ns (sync2) and 1113 ns (sync1). A set+wait+reset costs
  1535 ns and 1213 ns. A set or a reset alone costs 163 to 186 ns.
* **A draw of 3 vertices into 1 pixel costs 3.6 ns** on the GPU, recorded in 7.7 ns. A dispatch of 1 group costs
  5.8 ns, recorded in 15 ns.
* **Copies of 4 MiB are fast, probably from the cache.** A buffer copy of 4 MiB costs 2.2 us from device-local memory and 2.7 us from
  host-visible memory. A copy of 64 MiB into an rgba8 4096x4096 image costs 91.9 us (about 730 GB/s).
* **Clears are cheap.** `vkCmdClearColorImage` of rgba8 1024x1024 costs 2.7 us, of 4096x4096 20.4 us, and of rgba32f
  1024x1024 10.1 us.
* **A pass that loads and stores costs about 42 ns.** A pass with 3 or 4 rgba8 1024x1024 attachments that it clears
  costs 7.8 us and 10.6 us.
