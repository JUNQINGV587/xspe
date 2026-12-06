# Vulkan command prices on the HD Graphics 620 (KBL GT2F, ANV, 2026-12-05)

Measured with `tools/vkcost` of xspe over ssh on a laptop (its README.md gives the method). No cost model takes these
numbers yet. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, `prices.csv` the price
of each case.

## Machine

| | |
|---|---|
| Computer | a laptop with an Intel Core i3-7020U (2 cores, 4 threads), 4 GB, Gentoo Linux 6.18.57 x86_64 |
| GPU | Intel HD Graphics 620, vendorID 0x8086, deviceID 0x5921 (Mesa: KBL GT2F, chip kbl_gt2), PCI revision 0x06, integrated, Vulkan 1.4.354 |
| Driver | ANV, Mesa 26.1.8 (driverVersion 0x06801008), driver-id anv |
| Loader | none installed on that machine: this one's libvulkan.so.1 (1.4.357) beside vkcost, by LD_LIBRARY_PATH; the driver is the machine's own (Mesa's icd.d) |
| vkcost | built by clang 23.1.6 from main's `tools/vkcost` (version 3, case set 2), without wider vector instructions than the CPU has |
| Clocks | not recorded (run.sh samples NVIDIA's and AMD's only) |
| Timestamps | timestampPeriod 83.3 ns |

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 23:10 to 00:41 UTC, about 1100 s each | after the machine's own test suite had ended, nothing else of ours running | these prices |

A first seed 1 ran beside three test processes left over from that suite and was stopped and left out; the five
runs here started after they were gone.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **Copies run at about 5 GB/s**: 4 MiB in 864 us, 64 MiB in 13.9 ms.
* **A pass with one 1024x1024 rgba8 attachment and a depth one, cleared and stored, with a draw over half of it,
  costs 95 us**; `vkCmdClearColorImage` of 1024x1024 rgba8, 3.5 us.
* **A dispatch of 1 group costs 1.1 us**; a dispatch and a compute-to-compute barrier, 3.3 us for 1 group and
  33.4 us for 1024 groups of 64.
* **A draw of 3 vertices into 1 pixel costs 248 ns.**
* **A submit of an empty command buffer costs about 35 us** on the CPU.
