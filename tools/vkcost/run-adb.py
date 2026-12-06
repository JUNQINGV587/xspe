# SPDX-License-Identifier: GPL-3.0-or-later
"""vkcost on an Android device over adb: five runs, then the join, the fit and the summary.

Android has no POSIX shell to run run.sh with, so this runs on the computer the device is plugged
into. It pushes the vkcost binary built for Android (README.md, "Android") to a folder of its own
under /data/local/tmp, runs it with --seed 1 to 5, samples the GPU's load (and its clock where the
device lets the shell read it) every 250 ms into each run's clocks.csv, pulls each run's folder,
removes its folder from the device whatever happens, and joins the runs as aggregate.py, fit.py
and summarize.py do.

usage: python run-adb.py SERIAL VKCOST_BINARY OUT_DIR [vkcost options...]
       (--driver LIBRARY: a library on this computer, pushed beside vkcost; --missing-from RESULTS: a results
       folder on this computer, whose device.txt and vkcost.csv are pushed beside vkcost, and each run's run:
       line then names RESULTS as given here, not the copy on the device)
       -> OUT_DIR/seed1 ... seed5 (device.txt, vkcost.csv, progress.txt, run.txt, clocks.csv), OUT_DIR/joined
"""
import os
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REMOTE = "/data/local/tmp/vkcost-run"
SEEDS = (1, 2, 3, 4, 5)
SEED_TIMEOUT = 10800  # one run takes 7 to 9 minutes on a desktop card; a phone's GPU can take far longer
KGSL = "/sys/class/kgsl/kgsl-3d0"
# kgsl's watchdog, lengthened for the runs where adb is root: a submit kgsl times out loses the device and ends the
# run. On the POCO M3 (Adreno 610, Turnip) a submit whose median is 0.2 s took 3.1 s once, past drawobj_timeout's 2 s
KGSL_WATCHDOG = (("dispatch/drawobj_timeout", "30000"), ("ft_long_ib_detect", "0"))


def adb(serial, *args, timeout=120, check=True, **kw):
    p = subprocess.run(["adb", "-s", serial, *args], capture_output=True, text=True, timeout=timeout, **kw)
    if check and p.returncode != 0:
        sys.exit(f"run-adb.py: adb -s {serial} {' '.join(args)} ended with {p.returncode}: {p.stderr.strip()}")
    return p


def sample(serial, path, procs):
    """the GPU's load (gpubusy: busy and total time) and clock (gpuclk, Hz, where readable) every 250 ms, stamped
    with the computer's clock, until its adb process (put in PROCS) is killed"""
    loop = (f"while :; do c=$(cat {KGSL}/gpuclk 2>/dev/null); b=$(cat {KGSL}/gpubusy 2>/dev/null); "
            'echo "$c,$b"; sleep 0.25; done')
    with open(path, "w") as f:
        f.write("timestamp,gpuclk_hz,gpubusy_busy,gpubusy_total\n")
        p = subprocess.Popen(["adb", "-s", serial, "shell", loop], stdout=subprocess.PIPE, text=True)
        procs.append(p)
        for line in p.stdout:
            clk, _, busy = line.strip().partition(",")
            f.write(time.strftime("%Y-%m-%d %H:%M:%S") + f",{clk},{','.join(busy.split())}\n")


def watchdog_lengthen(serial, changed):
    """with adb root, KGSL_WATCHDOG's values set, each with its old one put in CHANGED as (file, old, new) before the
    next is touched, so that a stop between them puts back what was changed; nothing without root"""
    if adb(serial, "shell", "id -u", check=False).stdout.strip() != "0":
        return
    for f, new in KGSL_WATCHDOG:
        path = f"{KGSL}/{f}"
        old = adb(serial, "shell", f"cat {path} 2>/dev/null", check=False).stdout.strip()
        if not old:
            continue
        changed.append((f, old, new))
        adb(serial, "shell", f"echo {new} > {path}")
        got = adb(serial, "shell", f"cat {path}").stdout.strip()
        if got != new:
            sys.exit(f"run-adb.py: {path} is {got} after writing {new} to it (it was {old})")


def watchdog_restore(serial, changed):
    for f, old, new in changed:
        path = f"{KGSL}/{f}"
        adb(serial, "shell", f"echo {old} > {path}", check=False)
        got = adb(serial, "shell", f"cat {path}", check=False).stdout.strip()
        print(f"{path}: {got} again (it was {new} for the runs)" if got == old else
              f"run-adb.py: {path} is {got}, not its {old} of before the runs: put it back by hand", flush=True)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__.strip().split("\n\n")[-1])
    serial, binary, out, opts = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
    for o in opts:
        if o in ("--out", "--seed", "--list"):
            sys.exit(f"run-adb.py: {o} is this script's to give (each run's folder and seed), not an option to pass")
    # --driver LIBRARY names a file on the computer: it goes to the device beside vkcost
    driver = None
    if "--driver" in opts:
        at = opts.index("--driver")
        if at + 1 >= len(opts) or not os.path.isfile(opts[at + 1]):
            sys.exit(f"run-adb.py: --driver wants a Vulkan driver library on this computer; "
                     f"{opts[at + 1] if at + 1 < len(opts) else 'none'} is not a file")
        driver = opts[at + 1]
        opts[at + 1] = f"{REMOTE}/{os.path.basename(driver)}"
    # --missing-from RESULTS names a results folder on the computer: its two files go to the device
    missing = None
    if "--missing-from" in opts:
        at = opts.index("--missing-from")
        missing = opts[at + 1] if at + 1 < len(opts) else None
        lacks = [f for f in ("device.txt", "vkcost.csv") if not missing or not os.path.isfile(os.path.join(missing, f))]
        if lacks:
            sys.exit(f"run-adb.py: --missing-from wants a results folder on this computer with device.txt and "
                     f"vkcost.csv; {missing or 'none'} has no {' or '.join(lacks)}")
        opts[at + 1] = f"{REMOTE}/missing-from"
    if not os.path.isfile(binary):
        sys.exit(f"run-adb.py: {binary} is not a file: the vkcost built for Android (README.md, \"Android\")")
    state = adb(serial, "get-state", check=False)
    if state.stdout.strip() != "device":
        sys.exit(f"run-adb.py: no device {serial} on adb ({(state.stdout + state.stderr).strip()})")
    if adb(serial, "shell", f"ls -d {REMOTE} 2>/dev/null", check=False).stdout.strip():
        sys.exit(f"run-adb.py: {serial} already has {REMOTE}: another run's, or one that did not end; nothing done")
    os.makedirs(out, exist_ok=True)
    samplers = []
    changed = []
    try:
        watchdog_lengthen(serial, changed)
        note = ", ".join(f"{f} {old} -> {new}" for f, old, new in changed)
        if changed:
            print(f"kgsl watchdog for the runs (adb root): {note}; put back at the end", flush=True)
        adb(serial, "shell", f"mkdir -p {REMOTE}")
        adb(serial, "push", binary, f"{REMOTE}/vkcost", timeout=300)
        adb(serial, "shell", f"chmod 755 {REMOTE}/vkcost")
        if driver:
            adb(serial, "push", driver, f"{REMOTE}/{os.path.basename(driver)}", timeout=300)
        if missing:
            adb(serial, "shell", f"mkdir -p {REMOTE}/missing-from")
            for f in ("device.txt", "vkcost.csv"):
                adb(serial, "push", os.path.join(missing, f), f"{REMOTE}/missing-from/{f}", timeout=300)
        for s in SEEDS:
            run = os.path.join(out, f"seed{s}")
            os.makedirs(run, exist_ok=True)
            sampler = threading.Thread(target=sample, args=(serial, os.path.join(run, "clocks.csv"), samplers),
                                       daemon=True)
            sampler.start()
            start = time.time()
            cmd = f"cd {REMOTE} && ./vkcost --out seed{s} --seed {s} " + " ".join(f"'{o}'" for o in opts)
            try:
                p = adb(serial, "shell", cmd, timeout=SEED_TIMEOUT, check=False)
                rc, err = p.returncode, p.stderr
            except subprocess.TimeoutExpired as e:
                told = e.stderr.decode() if isinstance(e.stderr, bytes) else (e.stderr or "")
                rc, err = "timeout", f"{told}\nrun-adb.py: seed {s} still ran after {SEED_TIMEOUT} s"
            for p in samplers:
                p.kill()
            sampler.join(timeout=10)
            secs = int(time.time() - start)
            open(os.path.join(run, "progress.txt"), "w").write(err)
            open(os.path.join(run, "run.txt"), "w").write(f"exit {rc}, {secs} s\n")
            # a run vkcost refused may have made no folder: its message, below, says why
            for f in ("device.txt", "vkcost.csv"):
                adb(serial, "pull", f"{REMOTE}/seed{s}/{f}", os.path.join(run, f), timeout=300, check=rc == 0)
            dev = os.path.join(run, "device.txt")
            copy = f", missing-from {REMOTE}/missing-from ("
            if missing and os.path.exists(dev) and copy in open(dev).read():
                text = open(dev).read()
                with open(dev, "w") as d:
                    d.write(text.replace(copy, f", missing-from {missing} (", 1))
            if changed:
                with open(os.path.join(run, "device.txt"), "a") as d:
                    d.write(f"kgsl: {note} for the runs (run-adb.py, adb root), put back after them\n")
            print(f"seed {s}: exit {rc} in {secs} s -> {run}", flush=True)
            if rc != 0:
                sys.exit(f"run-adb.py: seed {s} ended with {rc}; its progress.txt ends: {err.strip()[-300:]}")
    finally:
        # a run stopped from here (Ctrl-C) leaves no sampler, no vkcost, no folder and no changed setting on the device
        for p in samplers:
            p.kill()
        adb(serial, "shell", f"pkill -f '^./vkcost --out seed'; rm -r {REMOTE}", check=False)
        watchdog_restore(serial, changed)
    joined = os.path.join(out, "joined")
    runs = [os.path.join(out, f"seed{s}") for s in SEEDS]
    for script, args in (("aggregate.py", [joined, *runs]), ("fit.py", [joined]), ("summarize.py", [joined])):
        p = subprocess.run([sys.executable, os.path.join(HERE, script), *args])
        if p.returncode != 0:
            sys.exit(f"run-adb.py: {script} ended with {p.returncode}")


if __name__ == "__main__":
    main()
