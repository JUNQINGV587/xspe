# Vulkan command prices on the Adreno 610 with Turnip (SM6115, 2026-12-05)

Measured with `tools/vkcost` of xspe over adb (`run-adb.py`; its README.md gives the method). No cost model takes
these numbers yet. `fits.csv` gives each command as `cost = A + B1*C1 + ...` with standard errors, `prices.csv` the
price of each case.

## Machine

| | |
|---|---|
| Phone | POCO M3 (model M2010J19CG), SoC Qualcomm SM6115 (`bengal`), Android 17 (build CP2A.260605.016), Linux 4.19.325 aarch64 |
| GPU | Adreno 610, vendorID 0x5143, deviceID 0x6010000 (no PCI revision on a phone), Vulkan 1.3.359 |
| Driver | Turnip T30: "PurpleVK public driver PurpleVK 26.3.0-devel (git-62ac221a33)", driver-id turnip, loaded by `--driver` as an Android HAL module (`vulkan.purple.so`, sha256 in `device.txt`). The phone's own driver was not used |
| vkcost | built for arm64 by the NDK's clang from #281's branch before it was rebased over #261 (e9fffd77, case set 1) |
| Clocks during the runs (kgsl, 1 s, samples with the GPU at least 50% busy) | 950 MHz in 87% of them (13871 of 15957); 320 to 900 MHz in the rest |
| Timestamps | timestampPeriod 33.1 ns |

The clocks were not locked. The phone ran nothing else of ours; its own apps were as its user left them.

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| `reference/` | 5 (`--seed 1` to `5`), 19:20 to 20:43 UTC, about 1240 s each | on its charger, adb root for the watchdog change (both below) | these prices |

`device.txt`'s first line says `vkcost: version 2, cases 1`. That version 2 is #281's build before its rebase: #261
took version 2 for case set 2 on main first, and #281's program became version 3 (`tools/vkcost/README.md`,
"Versions"). The case set, which decides where results go and what joins, is 1.

Power: at the start AC powered, charging (status 2), 96%, 28.9 C; at the end AC powered, full (status 5), 100%,
31.1 C (`dumpsys battery`). A first attempt on battery was stopped and is left out.

The kgsl watchdog: with its defaults the GPU's fault tolerance lost the device during a sweep (a submit that took
3.14 s, where kgsl's `dispatch/drawobj_timeout` is 2000 ms). For the runs, under adb root, `run-adb.py` set
`dispatch/drawobj_timeout` 2000 -> 30000 and `ft_long_ib_detect` 1 -> 0, and put both back after them (read back as
2000 and 1); adb was unrooted at the end, as the phone was before. `device.txt`'s `kgsl:` line records it.

## What the numbers are on a tiler

The Adreno 610 renders in tiles: a render pass is binned first and shaded tile by tile when it ends, so timestamps
written between the commands of one pass do not bracket the GPU work of one draw. Read the draw rows as the cost of
recording and binning a draw, not of shading it; a pass's whole cost shows in the `vkCmdBeginRendering+End` rows.
Barriers between timestamps measure 0 ns for the same reason: the work they order is not between the two writes.

## Main results

GPU time per command at the largest N, the median of the 5 runs.

* **Clearing on load costs what the target's bytes cost**: a pass with one 1024x1024 rgba8 attachment and a depth
  attachment, both cleared and stored, with a draw over half of it, 982 us; two colour attachments cleared and not
  stored 353 us, four 705 us; `vkCmdClearColorImage` of 1024x1024 rgba8 175 us. A pass that loads or does not care
  costs about 2.8 us.
* **Copies run at about 8 GB/s**: 4 MiB in 524 us, 64 MiB in 8.47 ms, from device-local or host-visible memory
  alike (one memory on this SoC).
* **A draw of 3 vertices into 1 pixel costs 869 ns** on the GPU, recorded in 625 ns; with the same pipeline bound
  again before it 3.0 us, with another pipeline 3.5 us.
* **A dispatch of 1 group costs 274 ns**; binding the same compute pipeline again 70 ns.
