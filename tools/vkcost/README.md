# vkcost

The GPU and CPU price of Vulkan commands on one machine, measured on the card, for
the Vulkan rows of a GPU cost model (`src/isa/spirv/cost/<vendor>/<family>/<chip>.lisp`,
[docs/cost.md](../../docs/cost.md); the commands are those of
[docs/gfx.md](../../docs/gfx.md) and `src/isa/vk`). A standalone Vulkan 1.3 program
in C99: headless (no surface), nothing of xspe linked in.

## Method

A case records N copies of a body in one command buffer between two
`vkCmdWriteTimestamp2` (`ALL_COMMANDS`). An empty timestamp pair recorded just
before it, in the same command buffer and state, is the baseline:

    GPU ns per command = ((t3 - t2) - (t1 - t0)) * timestampPeriod / N

N is 1, 4, 16 ... 4096. Each N runs 30 times after one warm-up run, and a row gives
the median, p5 and p95 of the runs. A sweep stops before a submit would take more
than 300 ms (the Windows TDR is 2 s), by the timestamps and by the CPU's clock
around the submit and its wait. On a tiling GPU (a phone's), the timestamps around
draws in a render pass leave out most of their time: those rows are not the
draws' cost. Before the first case, 2 s of heavy dispatches
bring the clocks up.

One process's p5..p95 is tight, but a case's median moves between processes by more
than that: it inherits the L2 and the clocks from the case before it. On the RTX 4090,
two runs in the same order agreed within 2% for the median case, but a third of the
cases moved by more than 10%, a few by 3x. So a price comes from several processes,
each with its own order of cases (`--seed N` shuffles them), joined by
`aggregate.py`: the median over the runs of each run's median, with the lowest and
highest run median beside it.

Metrics of `vkcost.csv`:

| metric | meaning |
|---|---|
| `gpu` | GPU ns per command at this N. At the largest N, the throughput price (commands that can overlap do) |
| `gpu_slope` | the marginal ns per command between the two largest N |
| `cpu_record` | CPU ns to record one body (the `vkCmd*` calls, through `vkGetDeviceProcAddr` pointers) |
| `cpu` | CPU ns of a call that records nothing: `vkQueueSubmit` with 1 to 64 command buffers, fences, timeline semaphores, submit-to-wait round trips |

The cases:

* sync: `vkCmdPipelineBarrier2` and `vkCmdPipelineBarrier` (memory, buffer and image
  layout barriers, in one stage and across stages, 1 to 16 barriers in one call),
  events (set, wait, reset; synchronization2 and the old calls)
* copies: buffer to buffer and buffer to image, 64 B to 64 MiB, from device-local
  and host-visible memory
* clears (`vkCmdClearColorImage`, `vkCmdClearDepthStencilImage`,
  `vkCmdClearAttachments`) and blits (scaled and unscaled, three formats, a format
  conversion)
* binds (pipelines, descriptor sets, push constants 4 to 128 B, push descriptors,
  descriptor buffers, vertex and index buffers) and dynamic state, each alone and
  with a 3-vertex draw into one pixel
* dynamic rendering begin and end, 1 to 4 colour attachments and depth, every load
  and store op, and the same with render pass objects
* compound prices: each draw with the pipeline it runs (trivial, medium and heavy
  fragment shaders, blend and depth on and off, 3 to 1M vertices, half the target or
  one pixel) and each dispatch with its compute shader (1 to 16384 groups)
* pairs and fused forms: dispatch + compute-to-compute barrier (1 to 1024 groups:
  a rasterizer's price per primitive drawn as a dispatch), barrier + copy, copy +
  copy against one call with two regions, two barriers against one merged barrier, a reorder of copies and
  barriers, clear + draw (clear image, load op clear, `vkCmdClearAttachments`),
  bind + draw

The device's extensions and features (synchronization2, dynamic rendering, extended
dynamic state 1 to 3, descriptor buffer, push descriptor) go to `device.txt`. A case
that needs an extension the device lacks is left out.

## Build

With the rest of xspe:

```sh
cmake -S . -B build -DXSPE_BUILD_VKCOST=ON && cmake --build build --target vkcost
```

Or on its own (it needs only the Vulkan loader and headers, and `glslc`):

```sh
cmake -S tools/vkcost -B build-vkcost -DCMAKE_BUILD_TYPE=Release && cmake --build build-vkcost
```

On Windows, the clang, CMake, Ninja and Vulkan packages of MSYS2 ucrt64 build it
("Run it on your card" has the line that ran).

## Run

Close everything that uses the GPU (games, video). Then:

```sh
tools/vkcost/run.sh build-vkcost/vkcost results/$(date +%F)      # Linux, BSD
```

```powershell
tools\vkcost\run.ps1 -Bin build-vkcost\vkcost.exe -Out results\2026-12-05   # Windows
```

The scripts sample the clocks every 250 ms into `clocks.csv`: with `nvidia-smi`
where it exists, else (`run.sh`, Linux) from an AMD card's amdgpu files (shader
and memory clock, load, temperature, power). `vkcost --only SUBSTRING` runs
only the cases whose command, variant or pipeline contain it; `--quick` runs N up
to 16 and 3 runs; `--runs N` sets the runs
of each N (1 to 63, 30 by default); `--seed N` shuffles the cases (0, the default,
keeps their order); `--validate` turns on `VK_LAYER_KHRONOS_validation` (use it
with `--quick`: the layer changes the CPU times); `--driver LIBRARY` (Linux and
Android) loads that Vulkan driver library itself, through its
`vk_icdGetInstanceProcAddr` (or `vkGetInstanceProcAddr`, or on Android the HAL
module its `HMI` symbol opens as `vk0`), instead of the system
loader's driver: a Mesa driver of one's own, or Turnip on Android, whose loader
gives a program of the shell only the system's driver. `device.txt` then says
`driver-library:` with its path and SHA-256; a library that cannot be read, does
not load or is no driver is refused, named, with why. vkcost measures the first
discrete GPU, else the first GPU; `device.txt` names it. `vkcost --list` prints
the version, the case set and every case in it, and needs no GPU. `--missing-from
RESULTS` runs only the cases a results folder of this device and driver lacks
("Completing older results").

For a price, run it 5 times with different seeds and join the runs with
`aggregate.py`, then `fit.py` (`fits.csv`, `fits.md`) and `summarize.py`
(`prices.csv`, `summary.md`): "Run it on your card" has the commands.

`fit.py` fits `cost = A + B1*C1 + B2*C2 + ...` for each command: A is the base
cost, each Bi the price of one instance of a category Ci (bytes, pixels, colour
attachments, barriers in one call, sets, vertices, covered pixels, groups, command
buffers in a submit). The points are the medians at the largest N, weighted by
1/y^2. Each coefficient has its standard error, and each group the worst relative
residual.

## Run it on your card

A card's prices come from five runs on it. Linux or BSD, with the Vulkan loader
and headers, `glslc`, CMake, a C compiler and Python 3, from the top of xspe:

```sh
cmake -S tools/vkcost -B build-vkcost -DCMAKE_BUILD_TYPE=Release && cmake --build build-vkcost
build-vkcost/vkcost --list | head -1
for s in 1 2 3 4 5; do tools/vkcost/run.sh build-vkcost/vkcost results/seed$s --seed $s || break; done
python3 tools/vkcost/aggregate.py results/joined results/seed1 results/seed2 results/seed3 results/seed4 results/seed5
python3 tools/vkcost/fit.py results/joined && python3 tools/vkcost/summarize.py results/joined
```

Windows, in PowerShell, with MSYS2 ucrt64's `bin` on `PATH` (clang, CMake, Ninja,
the Vulkan loader and headers, `glslc`); this build line ran on 2026-12-05 for the
RTX 4090's results:

```powershell
cmake -S tools\vkcost -B build-vkcost -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_BUILD_TYPE=Release; cmake --build build-vkcost
foreach ($s in 1..5) { tools\vkcost\run.ps1 -Bin build-vkcost\vkcost.exe -Out results\seed$s -Extra "--seed $s" }
python tools\vkcost\aggregate.py results\joined results\seed1 results\seed2 results\seed3 results\seed4 results\seed5
python tools\vkcost\fit.py results\joined; python tools\vkcost\summarize.py results\joined
```

Android (arm64), from a computer with the NDK and adb, the device on adb (USB or
wireless debugging): build with the NDK's toolchain and its `glslc`, then
`run-adb.py` pushes the binary to a folder of its own in `/data/local/tmp`, makes
the five runs, samples the GPU's load (and its clock, where the shell may read it)
from `/sys/class/kgsl`, pulls the runs, removes its folder from the device and
joins them:

```sh
NDK=$HOME/Android/Sdk/ndk/30.0.16248370
cmake -S tools/vkcost -B build-vkcost-android -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake -DANDROID_ABI=arm64-v8a \
    -DANDROID_PLATFORM=android-30 -DVulkan_GLSLC_EXECUTABLE=$NDK/shader-tools/linux-x86_64/glslc
cmake --build build-vkcost-android
python3 tools/vkcost/run-adb.py SERIAL build-vkcost-android/vkcost results/phone
```

`SERIAL` is the device's in `adb devices`. On Android, `device.txt` also says the
phone (`android:` the name it is sold under, from `ro.product.marketname`, else `ro.product.vendor.marketname`, the property named, and its model, platform, SoC (`ro.soc.model`), Android version and build): a phone has
no PCI revision, and that line, the vendorID and deviceID and the driver's build
name it. Where adb is root, `run-adb.py` lengthens kgsl's watchdog for the runs
(`dispatch/drawobj_timeout` to 30 s, `ft_long_ib_detect` off) and puts both back
after, also when stopped; `device.txt`'s `kgsl:` line says so. A submit kgsl times
out loses the device and ends the run, and a phone's GPU now and then takes a
submit far longer than its median (the POCO M3's Adreno 610 under Turnip: 3.1 s
for a submit whose median is 0.2 s, past kgsl's 2 s). It changes the phone's
watchdog, not what a run measures.

Android's loader gives a program of the shell the system's driver; vkcost needs
Vulkan 1.3 and its features, which an old one may lack (vkCreateDevice says -8,
VK_ERROR_FEATURE_NOT_PRESENT). Another driver, Turnip, is measured with
`--driver LIBRARY`, a library on the computer that `run-adb.py` pushes beside
vkcost:

```sh
python3 tools/vkcost/run-adb.py SERIAL build-vkcost-android/vkcost results/turnip --driver vulkan.turnip.so
```

`vkcost --list | head -1` says the version the runs will have. One run takes 7
minutes on an RTX 4090 and 8.5 on an RX 6700 XT. While they run, close what uses
the GPU (games, video, a browser playing video, emulators, other compute) and
build nothing; an open desktop is fine. A laptop stays on its charger, in its
performance mode.

The results come in by a pull request that adds the folder `aggregate.py` names,
`tools/vkcost/results/<vendor>/<family>/<chip>/<device>/<driver>/v<case set>/reference/`
([results/README.md](results/README.md) has the rule and the index): the files of
`results/joined` (`device.txt`, `vkcost.csv`, `fits.csv`, `fits.md`, `prices.csv`,
`summary.md`), each run's `clocks.csv` as `clocks-seed1.csv` to `clocks-seed5.csv`,
a row of the index, and beside `reference/` a `report.md`: the machine (GPU, driver,
OS, CPU), what else ran, the clocks during the runs, and what stands out. The folder
says what was measured, not when: `device.txt` says when (`measured:`, UTC), and the
deviceID with its PCI revision, which tells the products of one deviceID apart. Runs
again on the same case set take the place of the old ones; a new case set gets its
own `v` folder. A cost model then takes the reference ("Into a cost model").

## Completing older results

A device measured on an older case set lacks the cases a newer one added: case set 1
lacks case set 2's dispatch and barrier pair. `--missing-from RESULTS` measures only
those, without the hour of a full run. RESULTS is a results folder of the same device and
driver, a joined `reference/` or one run's folder. vkcost reads its `device.txt` (the
`vkcost:` line's case set, the `ids:` and `driver:` lines, the driver library's SHA-256
on `driver-library:`; a note `(added: ...)` on a line is left out) and its `vkcost.csv`
(each row's command, variant and pipeline), and measures each case of its own case set
that has no row there for its main metric (`gpu`, or `cpu` for a CPU case), and each case
`vkc_completes` in vkcost.c lists as changed since RESULTS' case set (from 1 to 2, none
changed). They run after the usual warm-up, in the seed's order; with `--only`, the
cases that match it too. Rows of RESULTS whose case the code's set dropped are listed on
the output, not measured.

vkcost refuses, with exit status 2 and the value found beside the one wanted: a RESULTS
without `device.txt` or `vkcost.csv`; a case set newer than the code's, one it cannot
complete, or none (a run from before versions); a RESULTS that lacks no case (`--only`
included), so that an empty run is never recorded; and once the device is open, another
GPU or driver (the `ids:` or `driver:` line, or the driver library's SHA-256, against this
run's). The folder's own checks come before the run's folder is made.

A run writes its folder as any other. Its `run:` line ends with
`missing-from RESULTS (case set 1, 4 of case set 2's 403 cases)`: the folder, its case
set, and how many of the code's cases it measured. Five seeds, as for a reference:

```sh
for s in 1 2 3 4 5; do tools/vkcost/run.sh build-vkcost/vkcost results/missing-seed$s --seed $s \
    --missing-from tools/vkcost/results/amd/rdna2/navi22/73df-c5/radv/v1/reference || break; done
python3 tools/vkcost/aggregate.py results/missing results/missing-seed1 results/missing-seed2 \
    results/missing-seed3 results/missing-seed4 results/missing-seed5
python3 tools/vkcost/fit.py results/missing && python3 tools/vkcost/summarize.py results/missing
```

`run.ps1` takes it in `-Extra "--seed $s --missing-from RESULTS"`; `run-adb.py SERIAL
BINARY OUT --missing-from RESULTS` pushes RESULTS' two files beside vkcost on the phone,
and each `run:` line names RESULTS as given on the computer. `aggregate.py` joins such runs
as any runs of the code's case set, never with full ones, and names their folder,
`<driver>/v2/missing/` beside the `v1/reference/` they complete. Their `report.md` and
their row of [results/README.md](results/README.md) say what they complete; nothing is
merged into the older folder or relabelled. The report also says what `aggregate.py`
prints: a partial run's cases follow only each other and run in minutes, not in a full
run's hour, so the state they inherit (L2, clocks, a phone's heat) differs from the full
run's.

## The result folder

A run writes one folder, plain text that can be zipped and sent as it is:

| file | what |
|---|---|
| `device.txt` | `key: value` lines, one each (a driver's value over several lines joined by `; `): `vkcost:` (the version and the case set, below), `measured:` (when the run began, ISO 8601 in UTC), `run:` (runs, the largest N, seed, `--only`, validation, and `--missing-from`'s folder and cases), `os:`, `android:` (on Android: the phone's model, platform, SoC, Android version and build), `device:` (the driver's name for it), `ids:` (vendorID, deviceID and the PCI revision in hex, where the system gives it, and the device type), `pci:` (the device's PCI address, with VK_EXT_pci_bus_info), `driver:`, `api:`, `timestampPeriod:`, the features and extensions the cases depend on, and every extension |
| `vkcost.csv` | one row per case, metric and N: `command,variant,size,pipeline,metric,n,median_ns,p5_ns,p95_ns,runs,cases` (the metrics above; `p5_ns` and `p95_ns` are empty for `gpu_slope`; `cases` is the case set) |
| `progress.txt`, `run.txt` | the run's own output and its exit status and seconds (`run.sh`, `run.ps1`) |
| `clocks.csv` | the clocks every 250 ms, where the script can read them (`run-adb.py`: the GPU's busy and total time, and its clock where readable) |

`aggregate.py OUT RUN...` writes a joined folder: `vkcost.csv` with `run_lo_ns`,
`run_hi_ns` and `nruns` before `cases`, and `device.txt` with a `joined:` line
naming each run in place of `run:` and the first and last run's `measured:`
(`2026-12-05T09:51:47Z/2026-12-05T10:25:05Z`). It also says the folder of
`results/` the join goes in. `fit.py` adds `fits.csv` and `fits.md`,
`summarize.py` `prices.csv` and `summary.md`.

## Versions

`device.txt`'s first line says what made the results:

    vkcost: version 3, cases 2 (fingerprint 6ff8ed89c8539916)

**cases** numbers the case set and the method: which rows a run writes and what
each measures. A case added, removed or changed, a new N, a new default of the
runs or a changed shader makes a new case set, and both numbers go up by one.
`aggregate.py` joins only runs of one case set, and of one device and driver: it
names each value it found and the runs that have it, and writes nothing. A run
from before versions has no `vkcost:` line; its case set is `none`, and such runs
join only each other. **version** numbers the program: any change to what it
writes or how it runs.

The fingerprint is an FNV-1a hash of the case set as the code builds it, with no
device: the method's constants, every case with every optional feature on (its
names, size, parameters, barriers, the resources it uses, the parts of a
sequence) and the CPU cases. vkcost refuses to run, and `vkcost --list` fails,
when the code's case set is not the one `VKCOST_CASES_FINGERPRINT` records: a
change to the cases cannot keep the old number. The message gives the new
fingerprint to record with the new number. The hash does not cover the shaders: a
shader change is a new case set too, by hand. The test `vkcost_cases` runs
`vkcost --list` (a build with `-DXSPE_BUILD_VKCOST=ON`, or this folder on its
own); `vkcost_scripts` checks `aggregate.py`'s refusals, and that `fit.py` and
`summarize.py` take a run of part of the cases.

| cases | from | what changed |
|---|---|---|
| 1 | vkcost's first version | the first case set |
| 2 | the dispatch and barrier pair | `pair dispatch+barrier`: a dispatch of 1 to 1024 groups, then a compute-to-compute barrier |

| version | cases | what changed |
|---|---|---|
| 1 | 1 | the first |
| 2 | 2 | the dispatch and barrier pair |
| 3 | 2 | `driver-id:`, `android:` and `driver-library:` in device.txt, `--driver`, the folder made; for a phone's GPU, the warm-up's submits kept short and a sweep's submit kept under 300 ms by the CPU's clock too |
| 4 | 2 | `--missing-from RESULTS` and the `run:` line's `missing-from` ("Completing older results") |

## Into a cost model

The `reference/` of a result folder is what a GPU model uses
(`nvidia/ada/ad102/2684-a1/nvidia/v1/reference` for `ad102`, with `report.md` above
it). The `vk` field of the model's entry in `gpu_models[]`
(`tools/costgen/costgen.c`) names it. A model goes by chip and results by product:
another device of the chip (an RX 6750 XT, `73df-c0`, beside the RX 6700 XT's
`73df-c5`) adds a result folder, and the chip's model takes the reference its maintainers choose. costgen reads its `fits.csv` and writes one `defvkcost` form for
each command and group into the model's file, with the GPU
fit and the CPU fit (`cpu_record`, or `cpu` for a call that records nothing).
`cost-command-price` in `src/core/cost.lisp` prices a command from them
([docs/cost.md](../../docs/cost.md)). Regenerate with the target `cost_gen`;
the test `cost_regen` checks the committed model against `fits.csv`. A card
whose chip no ucas run measured takes the shader rows of a measured chip of its
family (`navi22` takes `vangogh`'s). The model is then the build's for that
device, its chip or its family when its name goes in `src/isa/vk/gpus.lisp`
(docs/cost.md, the paragraph **GPU.**).

Nothing of a game goes into the results: the shaders and the data are the
program's own.
