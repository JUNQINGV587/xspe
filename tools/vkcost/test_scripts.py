# SPDX-License-Identifier: GPL-3.0-or-later
"""The scripts on small run folders. aggregate.py: runs of one case set and device join; runs of
different case sets, devices or drivers, a run from before versions among versioned ones, and a
vkcost.csv of another case set than its device.txt are refused, with each value and its runs named
and nothing written; a join's dates and its folder. fit.py and summarize.py: a joined run of
dispatches alone (vkcost --only). results/: each run in the folder its device.txt names, and
results/README.md's table holding a row for each, as its device.txt says.
usage: python test_scripts.py (exit 0: every check passed)"""
import csv
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
failed = []


def run_dir(root, name, cases=1, device="AMD Radeon RX 6700 XT (RADV NAVI22)", driver="radv Mesa 26.2.6",
            ids="vendorID 0x1002, deviceID 0x73df, revision 0xc5, discrete", csv_cases=None, median=100.0, seed=1):
    """a run folder as vkcost writes it; cases None: a run from before versions (no vkcost: line, no column)"""
    d = os.path.join(root, name)
    os.makedirs(d)
    with open(os.path.join(d, "device.txt"), "w") as f:
        if cases is not None:
            f.write(f"vkcost: version {cases}, cases {cases} (fingerprint 7ccf5a95d58d91a6)\n")
            f.write(f"measured: 2026-12-05T1{seed}:00:00Z\n")
            f.write(f"run: runs 30, n 1 to 4096, seed {seed}, only (every case), validation off\n")
        f.write(f"device: {device}\nids: {ids}\ndriver: {driver}\ndriver-id: radv (VkDriverId 3)\napi: 1.4.335\n")
    cols = ["command", "variant", "size", "pipeline", "metric", "n", "median_ns", "p5_ns", "p95_ns", "runs"]
    col_cases = cases if csv_cases is None else csv_cases
    with open(os.path.join(d, "vkcost.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(cols + (["cases"] if col_cases is not None else []))
        for n in (1, 4):
            row = ["vkCmdDraw", "3 vertices, 1 pixel", 0, "trivial", "gpu", n, f"{median + n:.2f}", "90.00",
                   "130.00", 30]
            w.writerow(row + ([col_cases] if col_cases is not None else []))
    return d


def script(name, *args):
    p = subprocess.run([sys.executable, os.path.join(HERE, name), *args], capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def aggregate(out, *runs):
    return script("aggregate.py", out, *runs)


def dispatch_run(root, name, seed):
    """a run of vkcost --only "groups of 64": dispatches of three pipelines, no draw"""
    d = run_dir(root, name, seed=seed)
    with open(os.path.join(d, "vkcost.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["command", "variant", "size", "pipeline", "metric", "n", "median_ns", "p5_ns", "p95_ns", "runs",
                    "cases"])
        for g in (1, 64):
            for pipe, base in (("trivial", 10), ("medium", 40), ("heavy", 1200)):
                for n in (1, 4, 16):
                    ns = base * g ** 0.5 + seed
                    w.writerow(["vkCmdDispatch", f"{g} groups of 64", g, pipe, "gpu", n, f"{ns:.2f}",
                                f"{ns * 0.9:.2f}", f"{ns * 1.1:.2f}", 3, 1])
                    w.writerow(["vkCmdDispatch", f"{g} groups of 64", g, pipe, "cpu_record", n, "30.00", "28.00",
                                "35.00", 3, 1])
    return d


def check(name, ok, detail=""):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f": {detail}"))
    if not ok:
        failed.append(name)


with tempfile.TemporaryDirectory() as t:
    a = run_dir(t, "a", seed=1, median=100)
    b = run_dir(t, "b", seed=2, median=110)
    c = run_dir(t, "c", seed=3, median=120)
    rc, msg = aggregate(os.path.join(t, "abc"), a, b, c)
    rows = list(csv.DictReader(open(os.path.join(t, "abc", "vkcost.csv")))) if rc == 0 else []
    check("one case set joins", rc == 0 and len(rows) == 2, msg)
    check("the median of the run medians, lo and hi",
          rows and (rows[0]["median_ns"], rows[0]["run_lo_ns"], rows[0]["run_hi_ns"], rows[0]["nruns"],
                    rows[0].get("cases")) == ("111.00", "101.00", "121.00", "3", "1"), rows[:1])
    path = os.path.join(t, "abc", "device.txt")
    dev = open(path).read() if os.path.exists(path) else ""
    check("device.txt: vkcost: kept, run: lines joined",
          "vkcost: version 1, cases 1" in dev and "joined: 3 runs: a (runs 30, n 1 to 4096, seed 1," in dev
          and "c (runs 30, n 1 to 4096, seed 3," in dev and "\nrun: " not in dev, dev)
    check("device.txt: measured: the first and the last run's",
          "\nmeasured: 2026-12-05T11:00:00Z/2026-12-05T13:00:00Z\n" in dev, dev)
    check("the join's folder in results/",
          "its folder in tools/vkcost/results: amd/rdna2/navi22/73df-c5/radv/v1/reference" in msg, msg)

    v2 = run_dir(t, "v2", cases=2)
    out = os.path.join(t, "mixed")
    rc, msg = aggregate(out, a, b, v2)
    check("case sets 1 and 2 refused, each named with its runs",
          rc != 0 and "'1' in " + a + ", " + b in msg and "'2' in " + v2 in msg and not os.path.exists(out), msg)

    old1 = run_dir(t, "old1", cases=None)
    old2 = run_dir(t, "old2", cases=None, median=105)
    rc, msg = aggregate(os.path.join(t, "old"), old1, old2)
    rows = list(csv.DictReader(open(os.path.join(t, "old", "vkcost.csv")))) if rc == 0 else []
    check("runs from before versions join each other (case set none)",
          rc == 0 and "case set none" in msg and rows and rows[0].get("cases") == "", msg)
    rc, msg = aggregate(os.path.join(t, "oldnew"), old1, a)
    check("a run from before versions with a versioned one refused",
          rc != 0 and "'none' in " + old1 in msg and "'1' in " + a in msg, msg)

    other = run_dir(t, "other", device="AMD Radeon RX 6800 XT (RADV NAVI21)",
                    ids="vendorID 0x1002, deviceID 0x73bf, discrete")
    rc, msg = aggregate(os.path.join(t, "dev"), a, other)
    check("two devices refused, both named",
          rc != 0 and "RX 6700 XT" in msg and "RX 6800 XT" in msg and other in msg, msg)
    drv = run_dir(t, "drv", driver="radv Mesa 26.3.0")
    rc, msg = aggregate(os.path.join(t, "drv-out"), a, drv)
    check("two drivers refused, both named", rc != 0 and "26.2.6" in msg and "26.3.0" in msg, msg)

    split = run_dir(t, "split", cases=1, csv_cases=2)
    rc, msg = aggregate(os.path.join(t, "split-out"), split)
    check("a vkcost.csv of case set 2 beside a device.txt of 1 refused",
          rc != 0 and "case set 2" in msg and "says 1" in msg, msg)

    rc, msg = aggregate(os.path.join(t, "none"), os.path.join(t, "missing"))
    check("a run folder without device.txt refused", rc != 0 and "device.txt does not exist" in msg, msg)

    joined = os.path.join(t, "disp")
    rc, msg = aggregate(joined, *(dispatch_run(t, f"d{i}", i) for i in (1, 2, 3)))
    rc_fit, msg_fit = script("fit.py", joined) if rc == 0 else (rc, msg)
    rc_sum, msg_sum = script("summarize.py", joined) if rc == 0 else (rc, msg)
    path = os.path.join(joined, "summary.md")
    summary = open(path).read() if os.path.exists(path) else ""
    check("fit.py and summarize.py take a run of dispatches alone",
          rc == 0 and rc_fit == 0 and rc_sum == 0 and "No draw case in these runs" in summary
          and "| heavy |" in summary, msg + msg_fit + msg_sum)


# the folder of a run by its device.txt, as aggregate.py says it
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True  # no __pycache__ in the source tree
import aggregate  # noqa: E402

table = aggregate.gpu_table()
for keys, want in (
        ({"vkcost": "version 1, cases 1", "device": "AMD Radeon RX 6750 XT (RADV NAVI22)",
          "ids": "vendorID 0x1002, deviceID 0x73df, revision 0xc0, discrete",
          "driver-id": "amdvlk (VkDriverId 2)"}, "amd/rdna2/navi22/73df-c0/amdvlk/v1"),
        ({"vkcost": "version 2, cases 2", "device": "AMD Radeon RX 6800 XT (RADV NAVI21)",
          "ids": "vendorID 0x1002, deviceID 0x7fff, revision 0xc1, discrete",
          "driver-id": "radv (VkDriverId 3)"}, "amd/rdna2/navi21/7fff-c1/radv/v2"),
        ({"vkcost": "version 1, cases 1", "device": "NVIDIA GeForce RTX 4090 Laptop GPU",
          "ids": "vendorID 0x10de, deviceID 0x2757, revision unknown, discrete",
          "driver-id": "nvk (VkDriverId 24)"}, "nvidia/ada/ad103/2757/nvk/v1"),
        ({"vkcost": "version 1, cases 1", "device": "Adreno (TM) 830",
          "android": "POCO F8 Pro (ro.product.marketname), model 2510DPC44G (ro.product.model), platform sun "
                     "(ro.board.platform), soc Qualcomm SM8750 (ro.soc.manufacturer, ro.soc.model), Android 16, build X",
          "ids": "vendorID 0x5143, deviceID 0x44050001, revision unknown (no PCI address), integrated",
          "driver-id": "qualcomm (VkDriverId 8)"}, "qualcomm/adreno8/adreno830/sm8750/qualcomm/v1"),
        ({"vkcost": "version 1, cases 1", "device": "Turnip Adreno (TM) 610",
          "android": "POCO M3 (ro.product.vendor.marketname), model M2010J19CG (ro.product.model), platform bengal "
                     "(ro.board.platform), soc Qualcomm SM6115 (ro.soc.manufacturer, ro.soc.model), Android 17, build X",
          "ids": "vendorID 0x5143, deviceID 0x6010000, revision unknown (no PCI address), integrated",
          "driver-id": "turnip (VkDriverId 18)"}, "qualcomm/adreno6/adreno610/sm6115/turnip/v1"),
        ({"vkcost": "version 1, cases 1", "device": "Intel(R) UHD Graphics 630 (CFL GT2)",
          "ids": "vendorID 0x8086, deviceID 0x3e92, revision 0x02, integrated"},
         "intel/unknown/8086-3e92/3e92-02/unknown/v1")):
    got = aggregate.result_folder(keys, table)
    check(f"folder of {keys['device']}", got == want, f"{got}, wanted {want}")

# results/: every run where its device.txt says, and results/README.md's table as the folders and files say
RES = os.path.join(HERE, "results")
index = [[c.strip().strip("`") for c in line.strip().strip("|").split("|")]
         for line in open(os.path.join(RES, "README.md"), encoding="utf-8") if line.startswith("| ")]
head = index[0]
col = {name: head.index(name) for name in ("deviceID:revision", "cases", "measured", "driver", "folder", "runs")}
rows = {c[col["folder"]]: c for c in index[1:] if len(c) == len(head) and not c[0].startswith("---")}
versions = sorted(os.path.relpath(d, RES).replace(os.sep, "/") for d, subdirs, files in os.walk(RES)
                  if re.match(r"v\d+$", os.path.basename(d)))
check("results/: folders by version", len(versions) >= 2, versions)
for v in versions:
    row = rows.pop(v, None)
    runs = sorted(r for r in os.listdir(os.path.join(RES, v)) if os.path.isfile(os.path.join(RES, v, r, "device.txt")))
    if not row:
        check(f"results/README.md has a row for {v}", False, "none")
        continue
    listed = sorted(x.strip(" `") for x in row[col["runs"]].split(","))
    check(f"{v}: its runs in the table", runs == listed, f"{runs} against {listed}")
    for r in runs:
        _, keys = aggregate.device_lines(os.path.join(RES, v, r))
        m = re.search(r"vendorID 0x([0-9a-f]+), deviceID 0x([0-9a-f]+), revision (0x([0-9a-f]+)|unknown)",
                      keys.get("ids", ""))
        ident = (f"{m.group(1)}:{m.group(2)}" + (f":{m.group(4)}" if m.group(4) else "")) if m else "(no ids:)"
        got = aggregate.result_folder(keys, table)
        check(f"{v}/{r}: in the folder its device.txt names", got == v, got)
        check(f"{v}/{r}: the table's case set, deviceID, date and driver",
              (aggregate.case_set(keys), ident, keys.get("measured", "")[:10])
              == (row[col["cases"]], row[col["deviceID:revision"]], row[col["measured"]])
              and keys.get("driver", "").startswith(row[col["driver"]]),
              f"{aggregate.case_set(keys)} {ident} {keys.get('measured', '')[:10]} {keys.get('driver')} against {row}")
check("results/README.md: no row without its folder", not rows, list(rows))

sys.exit(1 if failed else 0)
