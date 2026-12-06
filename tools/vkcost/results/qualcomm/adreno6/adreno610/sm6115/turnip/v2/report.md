# The dispatch and barrier pair on the Adreno 610 with Turnip (SM6115, case set 2)

`missing/` completes `../v1/reference`: it holds the 4 cases of case set 2 that case set 1 lacks, the pair
"dispatch + compute-to-compute barrier" at 1, 16, 64 and 1024 groups of 64, and nothing else. Five runs of
`run-adb.py ... --driver vulkan.purple.so --missing-from tools/vkcost/results/qualcomm/adreno6/adreno610/sm6115/turnip/v1/reference`
(`--seed 1` to `5`), 2026-12-06 11:08:14 to 11:09:00 UTC, about 11 s each, vkcost version 4 built for arm64 by the
NDK's clang. The phone, the driver (the same library, sha256 in `device.txt`) and the method are `../v1/report.md`'s;
nothing is merged into `v1/reference` or relabelled.

A partial run's cases follow only each other and run in minutes, not in a full run's hour, so the state they
inherit (L2, clocks, a phone's heat) differs from the full run's.

Conditions: on its charger, full (status 5, 100%), 23.6 C before and 24.0 C after (`dumpsys battery`), screen off.
adb was not root this time, so kgsl's watchdog kept its defaults and the shell could not read the GPU's clock
(`clocks-seed*.csv` have the load only). The phone's own apps ran as its user left them: Discord took about 130% of a
CPU in the background when the runs began.

GPU time per command at the largest N, the median of the 5 runs (lowest and highest run beside it), against the
dispatch alone from `../v1/reference`:

| groups of 64 | dispatch alone (v1) | dispatch + barrier |
|---|---|---|
| 1 | 403 ns (403 to 1035) | 553 ns (542 to 1257) |
| 16 | (no case) | 2.34 us (2.34 to 3.41) |
| 64 | 4.32 us (3.92 to 6.92) | 4.41 us (4.41 to 5.48) |
| 1024 | 49.6 us (49.6 to 49.6) | 49.7 us (49.7 to 49.7), largest N 1024 |

A barrier after each dispatch costs about 150 ns at one group and nearly nothing from 64 groups on: on this GPU
consecutive dispatches already run one after another, unlike the RX 6700 XT, where the barrier adds about half a
microsecond at every size (`amd/rdna2/navi22/73df-c5/radv/v2/report.md`).
