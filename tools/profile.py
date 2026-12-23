"""Profile a dedicated preview process. Never attach to a signed-in client."""
import argparse
import ctypes
import os
from pathlib import Path
import subprocess
import tempfile
import time

parser = argparse.ArgumentParser()
parser.add_argument("--rooms-only", action="store_true", help="omit popovers, editing and scrolling")
options = parser.parse_args()
app = Path(os.environ.get("LATTICE_APP_DIR", Path.home() / "Applications"))
binary = app / "Lattice.app/Contents/MacOS/Lattice"
args = [binary, "--benchmark"]
if options.rooms_only:
    args.append("--rooms-only")

dest = Path(tempfile.mkdtemp(prefix="Lattice-profile.", dir="/tmp"))
print("Preview memory samples and footprint reports in", dest, flush=True)
# Darwin rusage_info_v2 starts with a 16-byte UUID followed by UInt64 fields.
usage = (ctypes.c_uint64 * 64)()
rusage = ctypes.CDLL(None).proc_pid_rusage
peaks = {}
reports = []
start = time.monotonic()
with subprocess.Popen(args, env=dict(os.environ, APP_SNAPSHOT=str(dest))) as child, \
        (dest / "samples.csv").open("w") as samples:
    print("seconds,physical_MiB,resident_MiB", file=samples)
    while child.poll() is None:
        if rusage(child.pid, 2, ctypes.byref(usage)):
            break
        t = time.monotonic() - start
        physical, resident = usage[9] >> 20, usage[8] >> 20
        print(f"{t:.3f},{physical},{resident}", file=samples)
        stage = "launch" if t < 3 else "idle" if t < 5 else "interaction"
        peaks[stage] = max(peaks.get(stage, 0), physical)
        path = dest / (stage + ".txt")
        if not path.exists() and (stage == "idle" or physical > 175):
            with path.open("w") as report:
                reports.append(subprocess.Popen(["footprint", "-p", str(child.pid)], stdout=report))
        time.sleep(0.025)
    result = child.wait()
for process in reports:
    process.wait()
print("Sampled peak MiB", peaks)
raise SystemExit(result)
