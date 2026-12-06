# Vulkan command prices on the HD Graphics 5500 (BDW GT2, ANV, 2026-12-05)

Measured with `tools/vkcost` of xspe over ssh on a laptop (its README.md gives the method). No cost model takes these
numbers yet. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, `prices.csv` the price
of each case.

## Machine

| | |
|---|---|
| Computer | a laptop with an Intel Core i3-5005U (2 cores, 4 threads), 4 GB, Gentoo Linux 6.18.54 x86_64 |
| GPU | Intel HD Graphics 5500, vendorID 0x8086, deviceID 0x1616 (Mesa: BDW GT2), PCI revision 0x09, integrated, Vulkan 1.3.354 |
| Driver | Mesa 26.1.8's Intel Vulkan driver for Broadwell, hasvk (ANV left that generation to it), driverVersion 0x06801008; it reports ANV's VkDriverId, so the folder says anv |
| vkcost | built by clang 23.1.6 from main's `tools/vkcost` (version 3, case set 2), without wider vector instructions than the CPU has |
| Clocks | not recorded (run.sh samples NVIDIA's and AMD's only) |
| Timestamps | timestampPeriod 80 ns |

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 23:01 to 00:33 UTC, about 1100 s each | after the machine's own test suite had ended, nothing else of ours running | these prices |

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **Copies run at about 4 GB/s**: 4 MiB in 1.0 ms, 64 MiB in 18.6 ms.
* **A pass with one 1024x1024 rgba8 attachment and a depth one, cleared and stored, with a draw over half of it,
  costs 784 us**; `vkCmdClearColorImage` of 1024x1024 rgba8, 275 us.
* **A dispatch of 1 group costs 759 ns**; a dispatch and a compute-to-compute barrier, 3.2 us for 1 group and
  37.3 us for 1024 groups of 64.
* **A draw of 3 vertices into 1 pixel costs 162 ns.**
* **A submit of an empty command buffer costs about 73 us** on the CPU.
