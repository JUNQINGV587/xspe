# vkcost results

Each card's results, by what was measured:

    <vendor>/<family>/<chip>/<product>/<driver>/v<case set>/<run>/

- `vendor`: `amd`, `nvidia`, `intel`, `apple`... (from the vendorID);
- `family` and `chip`: `src/isa/vk/gpus.lisp`'s, in lower case (`rdna2/navi22`, `ada/ad102`); a chip the table lacks is
  `unknown/<vendorID>-<deviceID>`;
- `product`: the card, from the name its driver gives it, the brand words and the driver's part left out, letters and
  digits in lower case (`AMD Radeon RX 6700 XT (RADV NAVI22)`: `rx6700xt`); a phone, by the name it is sold
  under, else its model (`device.txt`'s `android:` line, `POCO F8 Pro`: `pocof8pro`);
- `driver`: `device.txt`'s `driver-id:`, the driver's short name from its VkDriverId (`radv`, `amdvlk`, `nvidia`,
  `nvk`, `qualcomm`, `turnip`, `anv`...): a command costs what the driver makes of it as much as what the chip does;
- `v<case set>`: `device.txt`'s `vkcost: ... cases N` (../README.md, "Versions"). A new folder only for a new case
  set; runs again on the same case set and setup take the place of the old files, which git keeps;
- `run`: `reference/` is the five runs a cost model takes; another name says what differs (`cold/`, the whole machine)
  or what it studies (`dispatch-barrier/`). `report.md` beside the runs says which run is which and what stands out.

`aggregate.py` says the folder of the runs it joins. When a run was made is data, not a name: `device.txt`'s
`measured:` (ISO 8601, UTC; a join gives its first and last run's). A chip has many products, and a deviceID can too:
1002:73df is an RX 6700, 6700 XT, 6750 XT, 6750 GRE, 6700M, 6800M or a TDC-235, which the PCI revision tells apart (libdrm's
`amdgpu.ids`; `device.txt`'s `ids:` line, where the system gives it). Results go by product; a cost model goes by
chip (`navi22` takes `rx6700xt`'s reference under RADV). The revision does not choose a model: the costs are the
chip's. The driver does not choose one today either; a model of a chip under one driver is possible later, its
results being apart already.

| vendor | family | chip | product | deviceID:revision | cases | measured | driver | folder | runs | model |
|---|---|---|---|---|---|---|---|---|---|---|
| amd | RDNA2 | NAVI22 | rx6700xt | 1002:73df:c5 | 1 | 2026-12-05 | radv Mesa 26.2.6 | `amd/rdna2/navi22/rx6700xt/radv/v1` | `reference`, `cold` | `navi22` |
| amd | RDNA2 | NAVI22 | rx6700xt | 1002:73df:c5 | 2 | 2026-12-05 | radv Mesa 26.2.6 | `amd/rdna2/navi22/rx6700xt/radv/v2` | `dispatch-barrier` | |
| nvidia | Ada | AD102 | rtx4090 | 10de:2684:a1 | 1 | 2026-12-05 | NVIDIA 621.01 | `nvidia/ada/ad102/rtx4090/nvidia/v1` | `reference` | `ad102` |

The test `vkcost_scripts` holds this table to the folders: a row for every `v<case set>` folder, its runs, and each
run's `device.txt` (case set, deviceID, revision, date, driver) and folder by the rule above. A run's `device.txt`
from before a line existed carries it marked as added, with its source.
