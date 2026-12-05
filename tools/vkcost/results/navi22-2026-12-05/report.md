# Vulkan command prices on the RX 6700 XT (NAVI22, 2026-12-05)

Measured with `tools/vkcost` of xspe (its README.md gives the method). These numbers
are the Vulkan rows of the `navi22` cost model. `fits.csv` gives each command as
`cost = A + B1*C1 + ...` with standard errors, `prices.csv` the price of each case.

## Machine

| | |
|---|---|
| GPU | AMD Radeon RX 6700 XT (NAVI22), vendorID 0x1002, deviceID 0x73df, Vulkan 1.4.354 |
| Driver | RADV, Mesa 26.2.6 (driverVersion 0x06802006), ACO |
| OS, CPU | Gentoo Linux, kernel 6.18.60; AMD Ryzen 5 7500F |
| vkcost | built by clang 23.1.6 from `tools/vkcost` as d0e10668 made it (case set 1, README.md "Versions") |
| Clocks during the runs (amdgpu, 250 ms, samples with the GPU at least 50% busy) | shader median 2620 MHz (p5 2525, max 2625); memory at 96 MHz in 53% of them, 1000 MHz in 26%, 456 or 675 MHz in the rest |
| Temperature, power | at most 66 C; median 94 W, at most 187 W |
| Timestamps | timestampPeriod 10 ns |
| Extensions | synchronization2, dynamicRendering, extendedDynamicState 1 and 2, VK_EXT_extended_dynamic_state3 (every state checked), VK_EXT_descriptor_buffer (UBO descriptor 16 B, offset alignment 4), VK_KHR_push_descriptor. `device.txt` lists every extension. |

The clocks were not locked. No game, emulator or other GPU work ran during the runs:
each held the GPU alone through the machine's lock.

## Which run is which

| folder | runs | conditions | used for |
|---|---|---|---|
| this folder | 5 (`--seed 1` to `5`), 06:51 to 07:33 | the GPU alone; the CPU split, other sessions' builds on the CPUs the run did not use | the `navi22` model |
| `cold-3-seeds/` | 3 (`--seed 1` to `3`), 07:57 to 08:22 | the whole machine: the builds ended first and none started. A fourth run was stopped and is left out. Near 08:05, at the end of seed 1, a test of about 5 s on one core ran outside the lock | the check below |
| `dispatch-barrier/` | 5, `--only ispatch`, 08:56 to 08:57 | as the first, with the vkcost of another branch, which adds the case "pair dispatch+barrier" (a case set after 1) | that case alone |

The runs are from before vkcost had versions: their `device.txt` has no `vkcost:` or
`ids:` line (the IDs above are vulkaninfo's), and `aggregate.py` joined them as case
set `none`. Each joined `device.txt` names its runs. Each run took 500 s.

## Main results, against the RTX 4090 (`../rtx4090-2026-12-05`)

GPU time per command at the largest N, the median of the 5 runs, unless a line says
otherwise.

* **A submit costs about 0.83 us more per command buffer** on RADV (the CPU time of
  `vkQueueSubmit`): 6.6 us with 1 command buffer, 11.8 us with 8, 58.6 us with 64.
  The RTX 4090 goes from 6.4 to 8.4 us. On this driver, few command buffers to a
  submit.
* **A submit and its wait on the CPU take 61 us** (`vkWaitForFences`,
  `vkWaitSemaphores` or `vkQueueWaitIdle` after an empty command buffer), against 31
  to 39 us on the RTX 4090.
* **A small copy to an image has a fixed price**: 16x16 rgba8 (1 KiB) costs 738 ns,
  against 23 ns; 1024x1024 from device-local memory costs 8.3 us, against 67 us.
  Small texture uploads are cheaper joined.
* **Clearing a whole 1024x1024 target costs 3 to 7 us whatever the way**: a pass
  with load op clear and a draw 8.0 us, the same pass with dontcare and a draw
  3.2 us; `vkCmdClearColorImage` of rgba8 6.7 us. A target that the draw covers whole
  need not be cleared.
* **Beginning and ending rendering** costs 221 ns with one colour attachment and
  616 ns with four (the RTX 4090: 20 and 25 ns).
* **A 4 MiB copy from host-visible memory** costs 145 us (about 29 GB/s), from
  device-local memory 8.5 us. On the RTX 4090 both cost about 7.9 us: the memory type
  the case takes there is device-local memory that the host sees (inferred from the
  numbers, not checked).
* **A small dispatch is cheaper**: 1 group of 64 costs 7.2 ns (trivial shader) and
  10.7 ns (medium), against 158 and 178 ns; 1024 groups 602 ns, against 890 ns.
* Recording on the CPU costs about as much as on the other machine: over the 361
  cases that record, the median of this card's `cpu_record` over the RTX 4090's is
  1.05.

The fits of a copy from host-visible memory follow their points poorly (the worst
point 57% off for `vkCmdCopyBuffer`, 77% for `vkCmdCopyBufferToImage`; the RTX
4090's are as poor): a byte costs less at 256 KiB than at 4 MiB, which one price a
byte cannot give. `prices.csv` has each size's price.

## The cold run against this one

Over the cases of at least 20 ns, the 3 cold runs' price over this folder's:

| metric | cases | median | p5 .. p95 |
|---|---|---|---|
| GPU (`gpu`) | 270 | 1.000 | 0.81 .. 1.24 |
| CPU recording (`cpu_record`) | 245 | 1.000 | 0.97 .. 1.02 |
| CPU calls (`cpu`) | 38 | 0.992 | 0.94 .. 1.01 |

The builds beside the runs did not move the CPU prices. A GPU price moves by up to a
fifth between the two joins, either way. The model takes the 5 runs.

## A dispatch followed by a barrier

`dispatch-barrier/`: a dispatch of the medium compute shader followed by a
compute-to-compute barrier, against the same dispatch left to overlap the next:

| groups of 64 | dispatch alone | dispatch + barrier |
|---|---|---|
| 1 | 8.6 ns | 482 ns |
| 16 | (no case) | 544 ns |
| 64 | 50 ns | 562 ns |
| 1024 | 611 ns | 1.41 us |

A barrier after each dispatch costs about half a microsecond: the dispatch drains
before the next one starts. The `navi22` model does not have it: its case set has
no such case.
