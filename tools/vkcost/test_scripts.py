# SPDX-License-Identifier: GPL-3.0-or-later
"""The scripts on small run folders. aggregate.py: runs of one case set and device join; runs of
different case sets, devices or drivers, a run from before versions among versioned ones, and a
vkcost.csv of another case set than its device.txt are refused, with each value and its runs named
and nothing written. fit.py and summarize.py: a joined run of dispatches alone (vkcost --only).
usage: python test_scripts.py (exit 0: every check passed)"""
import csv
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
failed = []


def run_dir(root, name, cases=1, device="AMD Radeon RX 6700 XT (RADV NAVI22)", driver="radv Mesa 26.2.6",
            ids="vendorID 0x1002, deviceID 0x73df, discrete", csv_cases=None, median=100.0, seed=1):
    """a run folder as vkcost writes it; cases None: a run from before versions (no vkcost: line, no column)"""
    d = os.path.join(root, name)
    os.makedirs(d)
    with open(os.path.join(d, "device.txt"), "w") as f:
        if cases is not None:
            f.write(f"vkcost: version {cases}, cases {cases} (fingerprint 7ccf5a95d58d91a6)\n")
            f.write(f"run: runs 30, n 1 to 4096, seed {seed}, only (every case), validation off\n")
        f.write(f"device: {device}\nids: {ids}\ndriver: {driver}\napi: 1.4.335\n")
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

sys.exit(1 if failed else 0)
