# SPDX-License-Identifier: GPL-3.0-or-later
"""Join the vkcost.csv of several runs (each its own process, its own case order: vkcost --seed).

One run's p5..p95 is the spread inside that run; the state a case inherits from the case
before it (the L2, the clocks) moves its median from run to run by more than that. The
price is the median over the runs of the runs' medians; run_lo and run_hi are the lowest
and highest run median.

The runs must be of one case set (device.txt's "vkcost:" line, README.md "Versions") and of
one device and driver (its "device:", "ids:" and "driver:" lines); else nothing is written and
the message names each value and the runs that have it. A run from before versions has no
"vkcost:" line: its case set is "none", and runs of "none" join only each other.

usage: python aggregate.py OUT_DIR RUN_DIR...   -> OUT_DIR/vkcost.csv, OUT_DIR/device.txt
columns: those of vkcost.csv (median_ns the median of the run medians, p5_ns and p95_ns the
         medians of the runs' p5 and p95), then run_lo_ns, run_hi_ns, nruns, cases
device.txt: the first run's, its "run:" line replaced by a "joined:" line naming each run and its
            "measured:" line by the first and last run's, an ISO 8601 interval
Then it says the folder of tools/vkcost/results the join goes in (results/README.md):
<vendor>/<family>/<chip>/<product>/<driver>/v<case set>/reference, the chip and family from
src/isa/vk/gpus.lisp, the product a phone's name (device.txt's android: line) or the GPU's, the driver
device.txt's driver-id: line.
"""
import csv
import os
import re
import statistics
import sys
from collections import OrderedDict

HERE = os.path.dirname(os.path.abspath(__file__))
GPUS = os.path.join(HERE, "..", "..", "src", "isa", "vk", "gpus.lisp")
VENDORS = {0x1002: "amd", 0x10de: "nvidia", 0x8086: "intel", 0x106b: "apple", 0x5143: "qualcomm", 0x13b5: "arm"}
BRANDS = {"amd", "ati", "radeon", "nvidia", "geforce", "intel", "intel(r)", "apple"}


def gpu_table(path=GPUS):
    """src/isa/vk/gpus.lisp's drivers, chips (name -> family), devices ((vendor, device) -> chip), names, families
    (name -> vendor): the forms cmake/costauto.cmake reads, one a line"""
    t = {"drivers": [], "chips": {}, "devices": {}, "names": [], "families": {}}
    for line in open(path, encoding="utf-8"):
        m = re.match(r'\(defgpudriver "([^"]+)"\)$', line.strip())
        if m:
            t["drivers"].append(m.group(1))
        m = re.match(r'\(defgpufamily "([^"]+)" #x([0-9a-f]+) ', line)
        if m:
            t["families"][m.group(1)] = int(m.group(2), 16)
        m = re.match(r'\(defgpuchip "([^"]+)" "([^"]+)" ', line)
        if m:
            t["chips"][m.group(1).upper()] = (m.group(1), m.group(2))
        m = re.match(r'\(defgpudevice #x([0-9a-f]+) #x([0-9a-f]+) "([^"]+)" ', line)
        if m:
            t["devices"][(int(m.group(1), 16), int(m.group(2), 16))] = m.group(3).upper()
        m = re.match(r'\(defgpuname #x([0-9a-f]+) :(exact|prefix) "([^"]+)" "([^"]+)"\)', line)
        if m:
            t["names"].append((int(m.group(1), 16), m.group(2), m.group(3), m.group(4).upper()))
    return t


def chip_of(vendor, device, name, t):
    """the chip of a device, as src/isa/vk/gpus.lisp finds it: its row, else its driver's name, else a name rule;
    None for none"""
    if (vendor, device) in t["devices"]:
        return t["devices"][(vendor, device)]
    for d in t["drivers"]:
        m = re.search(r"\(" + re.escape(d) + r" ([^ )]+)", name)
        if m and m.group(1).upper() in t["chips"]:
            chip = m.group(1).upper()
            if vendor is None or t["families"][t["chips"][chip][1]] == vendor:
                return chip
    for v, kind, text, chip in t["names"]:
        if v == vendor and (name == text if kind == "exact" else name.startswith(text)):
            return chip
    return None


def product_of(name):
    """the product a device name names: its words before the driver's " (", the brand words dropped, lower case,
    letters and digits: "AMD Radeon RX 6700 XT (RADV NAVI22)" -> rx6700xt"""
    words = name.split(" (")[0].split()
    while words and words[0].lower() in BRANDS:
        words.pop(0)
    return re.sub(r"[^a-z0-9]", "", "".join(words).lower()) or "unknown"


def result_folder(keys, t):
    """the folder of tools/vkcost/results a run of device.txt KEYS goes in, without its last part (reference,
    cold ...): <vendor>/<family>/<chip>/<product>/<driver>/v<case set>, the driver its driver-id: line's"""
    m = re.search(r"vendorID 0x([0-9a-f]+), deviceID 0x([0-9a-f]+)", keys.get("ids", ""))
    vendor, device = (int(m.group(1), 16), int(m.group(2), 16)) if m else (None, None)
    name = keys.get("device", "")
    chip = chip_of(vendor, device, name, t)
    if chip:
        family = t["chips"][chip][1].lower()
        chip = chip.lower()
    else:
        family, chip = "unknown", (f"{vendor:04x}-{device:04x}" if m else "unknown")
    vend = VENDORS.get(vendor, f"vendor-{vendor:04x}" if vendor is not None else "unknown")
    # a phone is its product, not its GPU: the name Android gives it (device.txt's android: line)
    phone = re.match(r"(.+?) \(ro\.product\.(?:marketname|model)\)", keys.get("android", ""))
    product = re.sub(r"[^a-z0-9]", "", phone.group(1).lower()) if phone else product_of(name)
    driver = (keys.get("driver-id", "").split() or ["unknown"])[0]
    return f"{vend}/{family}/{chip}/{product}/{driver}/v{case_set(keys)}"


def device_lines(d):
    """RUN_DIR/device.txt -> (its lines, {key: value} of its first "key: value" line of each key)"""
    path = os.path.join(d, "device.txt")
    if not os.path.exists(path):
        sys.exit(f"aggregate.py: {path} does not exist: a run folder holds device.txt and vkcost.csv (README.md)")
    lines = open(path, encoding="utf-8").read().splitlines()
    keys = {}
    for line in lines:
        m = re.match(r"([A-Za-z][A-Za-z-]*): (.*)$", line)
        if m and m.group(1) not in keys:
            keys[m.group(1)] = m.group(2)
    return lines, keys


def case_set(keys):
    """the case set of a run's device.txt: "1", or "none" for a run from before versions"""
    v = keys.get("vkcost")
    if v is None:
        return "none"
    m = re.search(r"\bcases (\d+)\b", v)
    if not m:
        sys.exit(f"aggregate.py: a vkcost: line without its case set: vkcost: {v}")
    return m.group(1)


def refuse_mixed(what, values):
    """VALUES: [(run, value)]; more than one value -> stop, naming each and its runs"""
    seen = OrderedDict()
    for run, v in values:
        seen.setdefault(v, []).append(run)
    if len(seen) > 1:
        parts = "; ".join(f"{v!r} in {', '.join(runs)}" for v, runs in seen.items())
        sys.exit(f"aggregate.py: the runs differ in {what}: {parts}. Runs that differ there do not join "
                 "(README.md, \"Versions\"); nothing written")


def main():
    if len(sys.argv) < 3:
        sys.exit("usage: python aggregate.py OUT_DIR RUN_DIR...")
    out, runs = sys.argv[1], sys.argv[2:]
    info = [(d, *device_lines(d)) for d in runs]
    refuse_mixed("case set (vkcost: ... cases N; none: a vkcost from before versions)",
                 [(d, case_set(k)) for d, _, k in info])
    for key in ("device", "ids", "driver"):
        refuse_mixed(f"{key} (device.txt's {key}: line)", [(d, k.get(key, "(no line)")) for d, _, k in info])
    cases = case_set(info[0][2])

    rows = OrderedDict()
    for d in runs:
        for r in csv.DictReader(open(os.path.join(d, "vkcost.csv"), newline="")):
            rc = r.get("cases") or "none"
            if rc != cases:
                sys.exit(f"aggregate.py: {d}/vkcost.csv has a row of case set {rc}, its device.txt says {cases}: "
                         "the two files are of different runs; nothing written")
            key = (r["command"], r["variant"], r["size"], r["pipeline"], r["metric"], int(r["n"]))
            rows.setdefault(key, []).append(r)

    # keep the rows that at least half the runs have (a sweep can stop at a different N)
    keys = [k for k, v in rows.items() if 2 * len(v) >= len(runs)]
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "vkcost.csv"), "w", newline="") as o:
        w = csv.writer(o, quoting=csv.QUOTE_MINIMAL)
        w.writerow(["command", "variant", "size", "pipeline", "metric", "n", "median_ns", "p5_ns", "p95_ns", "runs",
                    "run_lo_ns", "run_hi_ns", "nruns", "cases"])
        for k in keys:
            v = rows[k]
            med = [float(r["median_ns"]) for r in v]

            def m(col):
                x = [float(r[col]) for r in v if r[col] != ""]
                return f"{statistics.median(x):.2f}" if x else ""

            w.writerow(list(k[:5]) + [k[5], f"{statistics.median(med):.2f}", m("p5_ns"), m("p95_ns"),
                                      sum(int(r["runs"]) for r in v), f"{min(med):.2f}", f"{max(med):.2f}", len(v),
                                      "" if cases == "none" else cases])

    joined = "joined: %d runs: %s" % (len(runs), ", ".join(
        f"{os.path.basename(os.path.normpath(d))} ({k.get('run', 'no run: line')})" for d, _, k in info))
    when = sorted(k["measured"].split()[0] for _, _, k in info if "measured" in k)
    measured = f"measured: {when[0]}/{when[-1]}" if when else None
    with open(os.path.join(out, "device.txt"), "w", encoding="utf-8") as o:
        for line in info[0][1]:
            if line.startswith("run: "):
                line = joined
            elif line.startswith("measured: ") and measured:
                line = measured
            o.write(line + "\n")
        if "run" not in info[0][2]:
            o.write(joined + "\n")
    print(f"{len(keys)} rows from {len(runs)} runs of case set {cases} -> {out}/vkcost.csv, {out}/device.txt")
    if os.path.exists(GPUS):
        print(f"its folder in tools/vkcost/results: {result_folder(info[0][2], gpu_table())}/reference "
              "(results/README.md)")
    else:
        print(f"its folder in tools/vkcost/results: not said, {GPUS} does not exist (a copy of tools/vkcost "
              "outside xspe); results/README.md gives the rule")


if __name__ == "__main__":
    main()
