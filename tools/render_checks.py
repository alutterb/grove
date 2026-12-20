"""Measure Godot's actual GL submissions and check rendered ground clearance."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PROBE = "docs/measurements/occlusion.gd"
CASES = [
    ("occlusion", PROBE, "1024x768", "60", []),
    ("lod", "tests/lod_test.gd", "480x320", "20", ["--", "--render"]),
    ("terrain", "tests/terrain_test.gd", "800x600", "60", []),
]


def measure(engine):
    version = subprocess.check_output([engine, "--version"], text=True).strip()
    report = {"engine": version, "probe_sha256": hashlib.sha256((ROOT / PROBE).read_bytes()).hexdigest(),
              "renderer": "GL Compatibility", "results": {}}
    for name, script, resolution, fps, args in CASES:
        flags = ["--resolution", resolution, "--audio-driver", "Dummy", "--rendering-method",
                 "gl_compatibility", "--fixed-fps", fps, "--script", script, *args]
        result = subprocess.run([engine, *flags], text=True, cwd=ROOT, timeout=150,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        log = result.stdout.strip()
        print(log, flush=True)
        if (result.returncode or "0 failures" not in log or "ERROR:" in log
                or "OpenGL API" not in log or "SCRIPT ERROR" in log):
            raise SystemExit(f"Could not verify {name} in a real GL viewport.")
        report["results"][name] = {"argv": flags, "output": log, "passed": True}
    return report


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--engine", default=os.environ.get("GODOT", "godot"))
    cli.add_argument("--report", type=Path, help="New output path for the JSON results")
    opts = cli.parse_args()
    data = measure(opts.engine)
    if opts.report:
        with opts.report.open("x", encoding="utf8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.write("\n")
