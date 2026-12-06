# Vulkan command prices on the Adreno 830 with Turnip (SM8750, 2026-12-05)

Measured with `tools/vkcost` of xspe over adb (`run-adb.py`; its README.md gives the method). No cost model takes
these numbers yet. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, `prices.csv` the
price of each case. The same phone with its own driver: `../../qualcomm/v2`.

## Machine

| | |
|---|---|
| Phone | POCO F8 Pro (model 2510DPC44G), SoC Qualcomm SM8750 (`sun`), Android 16, Linux 6.6.77 aarch64 |
| GPU | Adreno 830, vendorID 0x5143, deviceID 0x44050001 (no PCI revision on a phone), Vulkan 1.4.359 under Turnip |
| Driver | Turnip T30: "PurpleVK public driver PurpleVK 26.3.0-devel (git-62ac221a33)", driver-id turnip, loaded by `--driver` as an Android HAL module (`vulkan.purple.so`, sha256 in `device.txt`), the same file as the Adreno 610's runs |
| vkcost | built for arm64 by the NDK's clang from main's `tools/vkcost` (version 3, case set 2) |
| Clocks | not recorded: adb is not root on this phone, and kgsl's clock and load files are root's |
| Timestamps | timestampPeriod 33.1 ns |

The clocks were not locked. The phone ran nothing else of ours.

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 23:12 to 00:16 UTC, about 950 s each | on its charger; adb not root, so kgsl's watchdog kept its defaults | these prices |

Power: at the start AC powered, charging (status 2), 99%, 40.7 C; at the end AC powered, full (status 5), 100%,
43.3 C (`dumpsys battery`). A quick run of the dispatch and barrier pair before them checked that Turnip runs on
this GPU.

## What the numbers are on a tiler

The Adreno 830 renders in tiles: a render pass is binned first and shaded tile by tile when it ends, so timestamps
written between the commands of one pass do not bracket the GPU work of one draw. Read the draw rows as the cost of
recording and binning a draw, not of shading it; a pass's whole cost shows in the `vkCmdBeginRendering+End` rows.
Barriers between timestamps measure 0 ns for the same reason.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **A pass with one 1024x1024 rgba8 attachment and a depth one, cleared and stored, with a draw over half of it,
  costs 24.7 us** (20 us with Qualcomm's driver); one that loads and does not care, 3.8 us (2 ns).
* **Copies run at about 40 GB/s**: 4 MiB in 98 us, 64 MiB in 1.58 ms (131 us and 2.39 ms with Qualcomm's driver).
* **`vkCmdClearColorImage` of 1024x1024 rgba8 costs 13.4 us** (21.6 us).
* **A draw of 3 vertices into 1 pixel costs 190 ns**, recorded in 333 ns; with Qualcomm's driver the timestamps
  around a draw measure nothing.
* **A dispatch of 1 group costs 279 ns** (906 ns); a dispatch and a compute-to-compute barrier, 2.6 us for 1 group
  (1.16 us) and 11.2 us for 1024 groups of 64 (16.6 us).
