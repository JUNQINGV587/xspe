# SPDX-License-Identifier: GPL-3.0-or-later
"""The scripts on small run folders. aggregate.py: runs of one case set and device join; runs of
different case sets, devices or drivers, a run from before versions among versioned ones, and a
vkcost.csv of another case set than its device.txt are refused, with each value and its runs named
and nothing written; a join's dates and its folder. fit.py and summarize.py: a joined run of
dispatches alone (vkcost --only). Runs of vkcost --missing-from: their join goes in v<case set>/missing and
names the folder it completes; such runs do not join full ones. results/: each run in the folder its
device.txt names, and results/README.md's table holding a row for each, as its device.txt says.
With --vkcost BINARY, that vkcost's --missing-from on folders made here: each refusal (no device.txt, no
vkcost.csv, no vkcost: line, a newer case set, one it cannot complete, nothing lacked, rows of another case
set) with exit 2, nothing written and both values in the message; with --lvp-icd FILE (lavapipe's loader
file) also another GPU and another driver refused, and a folder of case set 1 run on lavapipe measuring
exactly the pair dispatch+barrier's 4 cases.
usage: python test_scripts.py [--vkcost BINARY [--lvp-icd FILE]] (exit 0: every check passed)"""
import csv
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
failed = []


def run_dir(root, name, cases=1, device="AMD Radeon RX 6700 XT (RADV NAVI22)", driver="radv Mesa 26.2.6",
            ids="vendorID 0x1002, deviceID 0x73df, revision 0xc5, discrete", csv_cases=None, median=100.0, seed=1,
            missing=""):
    """a run folder as vkcost writes it; cases None: a run from before versions (no vkcost: line, no column);
    MISSING: the run: line's missing-from clause"""
    d = os.path.join(root, name)
    os.makedirs(d)
    with open(os.path.join(d, "device.txt"), "w") as f:
        if cases is not None:
            f.write(f"vkcost: version {cases}, cases {cases} (fingerprint 7ccf5a95d58d91a6)\n")
            f.write(f"measured: 2026-12-05T1{seed}:00:00Z\n")
            f.write(f"run: runs 30, n 1 to 4096, seed {seed}, only (every case), validation off{missing}\n")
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


RX6700XT_IDS = "vendorID 0x1002, deviceID 0x73df, revision 0xc5, discrete"
RADV = "radv Mesa 26.2.6 (driverVersion 0x06802006)"
PAIR = "pair dispatch+barrier"


def results_dir(root, name, listed, cases=1, vk=True, write_csv=True, skip=(PAIR,), ids=RX6700XT_IDS, driver=RADV,
                csv_cases=None):
    """a results folder of the cases vkcost --list gives (LISTED), one main-metric row each but SKIP's commands;
    vk False: no vkcost: line; write_csv False: no vkcost.csv"""
    d = os.path.join(root, name)
    os.makedirs(d)
    with open(os.path.join(d, "device.txt"), "w") as f:
        if vk:
            f.write(f"vkcost: version 2, cases {cases} (fingerprint 7ccf5a95d58d91a6)\n")
        f.write(f"device: a GPU\nids: {ids}\ndriver: {driver}\n")
    if write_csv:
        with open(os.path.join(d, "vkcost.csv"), "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["command", "variant", "size", "pipeline", "metric", "n", "median_ns", "p5_ns", "p95_ns",
                        "runs", "cases"])
            for line in listed:
                part = line.split(" | ")
                if part[1] in skip:
                    continue
                if part[0] == "gpu":
                    w.writerow([part[1], part[2], part[4], part[3], "gpu", 16, "10.00", "9.00", "11.00", 30,
                                csv_cases or cases])
                else:
                    w.writerow([part[1], part[2], 0, "", "cpu", 1, "5.00", "4.00", "6.00", 30, csv_cases or cases])
    return d


def vkcost_missing(root, binary, lvp_icd):
    """vkcost --missing-from: its refusals (exit 2, both values said); with lavapipe, another GPU and driver refused
    and a folder of case set 1 completed by exactly the pair's 4 cases"""
    root = os.path.join(root, "vkcost-missing")
    os.makedirs(root)
    env = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY")}
    listed = subprocess.run([binary, "--list"], capture_output=True, text=True, timeout=60).stdout.splitlines()[1:]
    check("vkcost --list gives the case set", len(listed) > 300, len(listed))

    def run(name, d, extra_env=None, timeout=60):
        out = os.path.join(root, name + "-out")
        p = subprocess.run([binary, "--out", out, "--quick", "--missing-from", d], capture_output=True, text=True,
                           env={**env, **(extra_env or {})}, timeout=timeout)
        return p.returncode, p.stderr, out

    def refused(name, d, wants, made=False, extra_env=None):
        rc, err, out = run(name, d, extra_env)
        check(f"--missing-from: {name} refused, the values said",
              rc == 2 and all(w in err for w in wants) and (made or not os.path.exists(out)),
              f"exit {rc}, out made {os.path.exists(out)}, said: {err}")
        return err

    empty = os.path.join(root, "empty")
    os.makedirs(empty)
    refused("a folder without device.txt", empty, [f"{empty}/device.txt cannot be read"])
    d = results_dir(root, "nocsv", listed, write_csv=False)
    refused("a folder without vkcost.csv", d, [f"{d}/vkcost.csv cannot be read"])
    d = results_dir(root, "novk", listed, vk=False)
    refused("a folder from before versions", d, [f"--missing-from {d}: its device.txt has no vkcost: line",
                                                 "this vkcost completes case sets 1 and 2"])
    d = results_dir(root, "newer", listed, cases=3)
    refused("a newer case set", d, ["its case set is 3, newer than this vkcost's 2", "case sets 1 and 2"])
    d = results_dir(root, "set0", listed, cases=0)
    refused("a case set it cannot complete", d, ["its case set is 0, which this vkcost (case set 2) cannot complete; "
                                                 "it completes case sets 1 and 2"])
    d = results_dir(root, "whole", listed, skip=())
    refused("a folder that lacks nothing", d, [f"--missing-from {d}: nothing to measure: its {len(listed)} rows of "
                                               "case set 1 have every case of case set 2"])
    d = results_dir(root, "split", listed, csv_cases=2)
    refused("a vkcost.csv of another case set than its device.txt", d, ["is a row of case set 2, its device.txt says 1"])
    if not lvp_icd:
        print("skip another GPU, another driver and a run on lavapipe: no --lvp-icd (no lavapipe where this was built)")
        return
    lvp = {"VK_ICD_FILENAMES": lvp_icd, "VK_DRIVER_FILES": lvp_icd}
    d = results_dir(root, "gpu", listed)
    err = refused("another GPU's folder", d, [f'is another GPU\'s: its ids: line is "{RX6700XT_IDS}", this device\'s '
                                              'is "vendorID 0x10005'], made=True, extra_env=lvp)
    m = re.search(r'this device\'s is "([^"]+)"', err)
    ids = m.group(1) if m else "(not said)"
    d = results_dir(root, "driver", listed, ids=ids)
    err = refused("another driver's folder", d, [f'is another driver\'s: its driver: line is "{RADV}", this run\'s '
                                                 'is "llvmpipe'], made=True, extra_env=lvp)
    m = re.search(r'this run\'s is "([^"]+)"', err)
    d = results_dir(root, "lavapipe", listed, ids=ids, driver=m.group(1) if m else "(not said)")
    rc, err, out = run("lavapipe", d, lvp, timeout=600)
    got = sorted({(r["command"], r["variant"]) for r in csv.DictReader(open(os.path.join(out, "vkcost.csv")))}) \
        if rc == 0 else []
    want = sorted((PAIR, f"dispatch {g} groups of 64; barrier compute->compute") for g in (1, 16, 64, 1024))
    check("a folder of case set 1 on lavapipe: exactly the pair's 4 cases measured", rc == 0 and got == want,
          f"exit {rc}: {got}; said {err[-600:]}")
    dev = open(os.path.join(out, "device.txt")).read() if rc == 0 else ""
    check("its run: line says what it completes",
          f", missing-from {d} (case set 1, 4 of case set 2's {len(listed)} cases)\n" in dev
          and dev.startswith("vkcost: version ") and "\nrun: " in dev.split("\nos: ")[0], dev[:600])


args = sys.argv[1:]
opts = {}
while args:
    o = args.pop(0)
    if o not in ("--vkcost", "--lvp-icd") or not args:
        sys.exit(f"test_scripts.py: {o} is not an option here, or wants its value\n{__doc__}")
    opts[o] = args.pop(0)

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

    # runs of vkcost --missing-from: their own folder, beside the one they complete
    clause = ", missing-from results/v1/reference (case set 1, 4 of case set 2's 403 cases)"
    m1, m2 = (run_dir(t, f"m{s}", cases=2, seed=s, missing=clause) for s in (1, 2))
    rc, msg = aggregate(os.path.join(t, "m"), m1, m2)
    path = os.path.join(t, "m", "device.txt")
    dev = open(path).read() if os.path.exists(path) else ""
    check("missing-from runs join, in v2/missing, naming the folder they complete and the caveat",
          rc == 0 and "its folder in tools/vkcost/results: amd/rdna2/navi22/73df-c5/radv/v2/missing" in msg
          and "it completes amd/rdna2/navi22/73df-c5/radv/v1/reference (the runs read results/v1/reference)" in msg
          and "the state they inherit (L2, clocks, a phone's heat) differs from the full run's" in msg, msg)
    check("the join's device.txt keeps each run's missing-from",
          "seed 2, only (every case), validation off, missing-from results/v1/reference (case set 1, 4 of case "
          "set 2's 403 cases))" in dev, dev)
    full = run_dir(t, "full2", cases=2, seed=3)
    out = os.path.join(t, "mixed-missing")
    rc, msg = aggregate(out, m1, full)
    check("a missing-from run and a full one refused, both named",
          rc != 0 and "'every case' in " + full in msg and "4 of case set 2's 403 cases\" in " + m1 in msg
          and not os.path.exists(out), msg)

    if "--vkcost" in opts:
        vkcost_missing(t, opts["--vkcost"], opts.get("--lvp-icd"))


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
    listed = sorted(re.sub(r" \(completes .*\)$", "", x).strip(" `") for x in row[col["runs"]].split(","))
    check(f"{v}: its runs in the table", runs == listed, f"{runs} against {listed}")
    for done in re.findall(r"\(completes `([^`]+)`\)", row[col["runs"]]):
        check(f"{v}: the folder it completes, {done}, is there", os.path.isdir(os.path.join(RES, v, "..", done)), done)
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
