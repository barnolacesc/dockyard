"""Run fresh, sequential Ghostty hosts and report aggregate lifecycle costs."""

import argparse
import collections
import json
import math
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]


def summary(values):
    ordered = sorted(values)
    if not ordered:
        return None
    return {
        "n": len(ordered),
        "min": round(ordered[0], 3),
        "median": round(statistics.median(ordered), 3),
        "p95": round(ordered[math.ceil(0.95 * len(ordered)) - 1], 3),
        "max": round(ordered[-1], 3),
    }


def child_exists(pid):
    try:
        os.kill(pid, 0)  # Existence check only, never send a signal.
        return True
    except ProcessLookupError:
        return False


def run_once(binary, resources, count):
    with tempfile.TemporaryDirectory(prefix="dy-views-") as directory:
        root = Path(directory)
        # Ghostty prepends exec on macOS, so the idle command needs its own shell.
        (root / ".lifecycle-fixture").write_text('set -eu\necho "$$" > "ready-$1"\nexec /bin/sleep 90\n')
        env = {
            "HOME": directory, "CFFIXED_USER_HOME": directory, "TMPDIR": directory,
            "XDG_CONFIG_HOME": str(root / ".config"), "SHELL": "/bin/sh",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "LLVM_PROFILE_FILE": "/dev/null",
            "GHOSTTY_RESOURCES_DIR": str(resources),
        }
        # Both endpoints use Darwin CLOCK_MONOTONIC, including inside the host.
        start = time.clock_gettime_ns(time.CLOCK_MONOTONIC)
        try:
            process = subprocess.run(
                [binary, str(count)], cwd=root, env=env, stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=45,
            )
        except subprocess.TimeoutExpired:
            process = None
        end = time.clock_gettime_ns(time.CLOCK_MONOTONIC)
        # A marker identifies only a synthetic child of this private fixture.
        pids = {int(p.read_text()) for p in root.glob("ready-*")}
        deadline = time.monotonic() + 2
        while any(child_exists(pid) for pid in pids):
            if time.monotonic() > deadline:
                raise RuntimeError("childCleanup")
            time.sleep(0.02)
        if process is None:
            raise RuntimeError("timeout")
        if process.returncode:
            for reason in ("fixture", "display", "engine", "mounted", "memory", "launch", "ready", "exited", "activated"):
                if f"Lifecycle probe failed: {reason}\n".encode() in process.stderr:
                    raise RuntimeError(reason)
            raise RuntimeError(f"probeExit{process.returncode}")
        if len(pids) != count:
            raise RuntimeError("missingChild")
        sample = json.loads(process.stdout)
    if root.exists():
        raise RuntimeError("directoryCleanup")
    if not start <= sample["readyNS"] <= sample["shutdownNS"] <= end:
        raise RuntimeError("invalidClock")
    if not 0.9e9 <= sample["idleNS"] <= 2e9:
        raise RuntimeError("interruptedIdle")
    sample["launchMs"] = (sample["readyNS"] - start) / 1e6
    sample["quitMs"] = (end - sample["shutdownNS"]) / 1e6
    sample["idleCPUPercent"] = 100 * sample["cpuNS"] / sample["idleNS"]
    sample["footprintMiB"] = sample["footprintBytes"] / 2**20
    sample["residentMiB"] = sample["residentBytes"] / 2**20
    return sample


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workers", type=int, default=1, choices=[1], help="Run one host at a time")
    parser.add_argument("--build-dir", type=Path, default=ROOT / "build/resource-profile")
    parser.add_argument("--count", type=int, choices=[0, 1, 3, 10, 20], required=True)
    parser.add_argument("--runs", type=int, default=3, choices=range(1, 6))
    args = parser.parse_args()
    build = args.build_dir.resolve()
    binary = build / "lifecycle"
    resources = build / "derived/Build/Products/Debug/Dockyard Debug.app/Contents/Resources/ghostty"
    if not binary.is_file() or not resources.is_dir():
        parser.error("Build the profiling app and lifecycle host first")
    samples = []
    errors = collections.Counter()
    for _ in range(args.runs):
        try:
            samples.append(run_once(binary, resources, args.count))
        except RuntimeError as error:
            errors[str(error)] += 1
        except (OSError, ValueError, KeyError) as error:
            errors[type(error).__name__] += 1

    metrics = ["launchMs", "quitMs", "idleCPUPercent", "footprintMiB", "residentMiB"]
    print(json.dumps({
        "surfaces": args.count,
        "nice": os.getpriority(os.PRIO_PROCESS, 0),
        "occluded": max(0, args.count - 1),
        "runs": args.runs,
        "passed": len(samples),
        "errors": errors,
        "cleanupVerified": not errors,
        "pressure": collections.Counter("/".join(s["pressure"]) for s in samples),
        "backingScale": sorted({s["backingScale"] for s in samples}),
        **{key: summary(s[key] for s in samples) for key in metrics},
        "switchMs": summary(ns / 1e6 for s in samples for ns in s["switchesNS"]),
    }, sort_keys=True))
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
