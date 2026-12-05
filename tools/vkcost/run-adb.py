# SPDX-License-Identifier: GPL-3.0-or-later
"""vkcost on an Android device over adb: five runs, then the join, the fit and the summary.

Android has no POSIX shell to run run.sh with, so this runs on the computer the device is plugged
into. It pushes the vkcost binary built for Android (README.md, "Android") to a folder of its own
under /data/local/tmp, runs it with --seed 1 to 5, samples the GPU's load (and its clock where the
device lets the shell read it) every 250 ms into each run's clocks.csv, pulls each run's folder,
removes its folder from the device whatever happens, and joins the runs as aggregate.py, fit.py
and summarize.py do.

usage: python run-adb.py SERIAL VKCOST_BINARY OUT_DIR [vkcost options...]
       (--driver LIBRARY: a library on this computer, pushed beside vkcost)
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
    if not os.path.isfile(binary):
        sys.exit(f"run-adb.py: {binary} is not a file: the vkcost built for Android (README.md, \"Android\")")
    state = adb(serial, "get-state", check=False)
    if state.stdout.strip() != "device":
        sys.exit(f"run-adb.py: no device {serial} on adb ({(state.stdout + state.stderr).strip()})")
    if adb(serial, "shell", f"ls -d {REMOTE} 2>/dev/null", check=False).stdout.strip():
        sys.exit(f"run-adb.py: {serial} already has {REMOTE}: another run's, or one that did not end; nothing done")
    os.makedirs(out, exist_ok=True)
    samplers = []
    try:
        adb(serial, "shell", f"mkdir -p {REMOTE}")
        adb(serial, "push", binary, f"{REMOTE}/vkcost", timeout=300)
        adb(serial, "shell", f"chmod 755 {REMOTE}/vkcost")
        if driver:
            adb(serial, "push", driver, f"{REMOTE}/{os.path.basename(driver)}", timeout=300)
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
            for f in ("device.txt", "vkcost.csv"):
                adb(serial, "pull", f"{REMOTE}/seed{s}/{f}", os.path.join(run, f), timeout=300)
            print(f"seed {s}: exit {rc} in {secs} s -> {run}", flush=True)
            if rc != 0:
                sys.exit(f"run-adb.py: seed {s} ended with {rc}; its progress.txt ends: {err.strip()[-300:]}")
    finally:
        # a run stopped from here (Ctrl-C) leaves no sampler, no vkcost and no folder on the device
        for p in samplers:
            p.kill()
        adb(serial, "shell", f"pkill -f '^./vkcost --out seed'; rm -r {REMOTE}", check=False)
    joined = os.path.join(out, "joined")
    runs = [os.path.join(out, f"seed{s}") for s in SEEDS]
    for script, args in (("aggregate.py", [joined, *runs]), ("fit.py", [joined]), ("summarize.py", [joined])):
        p = subprocess.run([sys.executable, os.path.join(HERE, script), *args])
        if p.returncode != 0:
            sys.exit(f"run-adb.py: {script} ended with {p.returncode}")


if __name__ == "__main__":
    main()
