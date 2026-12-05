# Vulkan command prices on the Adreno 830 with Qualcomm's driver (SM8750, 2026-12-05)

Measured with `tools/vkcost` of xspe over adb (`run-adb.py`; its README.md gives the method). No cost model takes
these numbers yet. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, `prices.csv` the
price of each case.

## Machine

| | |
|---|---|
| Phone | POCO F8 Pro (model 2510DPC44G), SoC Qualcomm SM8750 (`sun`), Android 16 (build BP2A.250605.0...), Linux 6.6.77 aarch64 |
| GPU | Adreno 830, vendorID 0x5143, deviceID 0x44050001 (no PCI revision on a phone), Vulkan 1.3.284 |
| Driver | the phone's own: Qualcomm's Adreno driver, build 2fbb164246 of 07/01/25, compiler E031.47.18.36 (driverVersion 0x80320030), driver-id qualcomm |
| vkcost | built for arm64 by the NDK's clang from main's `tools/vkcost` (version 3, case set 2) |
| Clocks | not recorded: adb is not root on this phone, and kgsl's clock and load files are root's |
| Timestamps | timestampPeriod 52.1 ns |

The clocks were not locked. The phone ran nothing else of ours.

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 21:32 to 22:51 UTC, about 1200 s each | on its charger; adb not root, so kgsl's watchdog kept its defaults | these prices |

Power: at the start AC powered, charging (status 2), 63%, 34.7 C; at the end AC powered, charging, 99%, 41.2 C
(`dumpsys battery`). An earlier attempt, before the phone was on its charger, was stopped and is left out.

## What the numbers are on a tiler

The Adreno 830 renders in tiles: a render pass is binned first and shaded tile by tile when it ends, so timestamps
written between the commands of one pass do not bracket the GPU work of one draw. With this driver a draw between
two timestamps measures 0 ns: read the draw rows as recording only, and a pass's cost in the
`vkCmdBeginRendering+End` rows. Barriers measure 0 ns for the same reason.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **A pass with one 1024x1024 rgba8 attachment and a depth one, cleared and stored, with a draw over half of it,
  costs 20 us**; one that loads or does not care, 2 ns.
* **Copies run at about 28 to 32 GB/s**: 4 MiB in 131 us, 64 MiB in 2.39 ms.
* **`vkCmdClearColorImage` of 1024x1024 rgba8 costs 21.6 us.**
* **A dispatch of 1 group costs 906 ns**; a dispatch and a compute-to-compute barrier, 1.16 us for 1 group,
  16.6 us for 1024 groups of 64 (`pair dispatch+barrier`, case set 2).
* **A draw records in about 300 ns** on the CPU.
