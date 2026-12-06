# Vulkan command prices on the RX 9060 XT with RADV (GFX1200, 2026-12-06)

Measured with `tools/vkcost` of xspe (`run.sh`; its README.md gives the method). These are the first numbers for a
GFX1200 card. No cost model takes them yet. `gpus.lisp` declares the GFX1200 chip with no model, and it has no device
row for the 9060 XT. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, and
`prices.csv` gives the price of each case.

## Machine

| | |
|---|---|
| GPU | AMD Radeon RX 9060 XT (RADV GFX1200), vendorID 0x1002, deviceID 0x7590, revision 0xc0, discrete, Vulkan 1.4.363 |
| Driver | radv Mesa 26.3.1-arch3.5 (driverVersion 0x06803001), driver-id radv |
| OS | Linux 7.3.7-2-cachyos x86_64 (CachyOS) |
| CPU | AMD Ryzen 5 3600 |
| vkcost | main at 09246180, version 3, case set 2 (fingerprint 6ff8ed89c8539916), Release build |
| Timestamps | timestampPeriod 10 ns |

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 02:59 to 03:37 UTC, about 451 s each | desktop open, no compiler and no other GPU work | these prices |

A first attempt stopped after one seed. `run.sh` lost its clock sampler on a busy temperature read, and its final
`kill` then failed. That run is left out. The five runs here used a scratch copy of `run.sh` where a transient sensor
read cannot stop the sampler and a stopped sampler cannot fail the run. The `run.sh` in the tree is unchanged. The
binary was built from the same vkcost source as commit `09246180`.

## Clocks

The `clocks-seedN.csv` files come from a sampler with the same columns and the same 250 ms interval as `run.sh`.
On this card the shader clock moves with the load. It reads from about 1600 MHz to 3486 MHz in each run, and its mean
stays near 2.9 GHz. Busy time averages about 94% and reaches 100% in every run. Power averages about 99 W, with peaks
from 193 W to 220 W, and the edge temperature stays from 41 C to 54 C. The first half and the second half of each run
have close clock means, so the runs show no long climb. The clocks were not locked.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **Barriers merge when many come together.** At N=4096, each `vkCmdPipelineBarrier2` costs 0.1 to 0.2 ns for
  images, buffers and memory, with 1 to 8 barriers in one call. One buffer barrier records in 70 ns, and 8 buffer
  barriers in one call record in 204 ns. One image barrier records in 102 to 108 ns.
* **Events cost what barriers do not.** A set and wait costs 1189 ns with sync2 and 1300 ns with sync1. A set, wait
  and reset costs 1626 ns with sync2 and 1565 ns with sync1. A set alone costs about 182 ns.
* **A draw of 3 vertices into 1 pixel costs 3.5 ns** on the GPU with a trivial pipeline, blend off and depth on. It
  records in 17.8 ns. A dispatch of 1 group costs 6.8 ns and records in 37.5 ns. A dispatch and barrier pair of 1
  group costs 746 ns, and of 1024 groups 1467 ns.
* **Copies of 4 MiB are faster from device-local memory.** A buffer copy of 4 MiB costs 10.5 us from device-local
  memory. A buffer to image copy of 4 MiB costs 10.0 us from device-local memory and 31.3 us from host-visible
  memory. A copy of 64 MiB to an image costs 5.04 ms from host-visible memory.
* **Clears cost by the pixels and the format.** `vkCmdClearColorImage` of rgba8 1024x1024 costs 5.0 us, of
  rgba8 4096x4096 41.8 us, and of rgba32f 1024x1024 20.2 us.
* **A pass that loads and stores costs tens of nanoseconds.** One rgba8 1024x1024 colour attachment costs 39.5 ns,
  and four cost 70.5 ns. A pass with three or four rgba8 1024x1024 attachments that it clears costs 15.1 us and
  20.2 us.
