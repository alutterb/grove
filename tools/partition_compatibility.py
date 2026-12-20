"""Repack every example from English and exercise it outside the editor."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import verify

ROOT = Path(__file__).resolve().parents[1]
PROBES = ["docs/measurements/compatibility.gd", "docs/measurements/compatibility_player.gd"]
INTERACT = {"sky_post", "ridge_house", "signal_atlas", "sun_archive", "relay_arena", "prism_garden", "first_light", "glaze_study", "night_signal"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--report", type=Path, help="New report file, never overwritten")
    args = parser.parse_args()
    engine = str(Path(shutil.which(args.engine) or args.engine).resolve())
    report = {"engine": subprocess.check_output([engine, "--version"], text=True).strip(),
              "scripts": {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
                          for name in [*PROBES, "tools/partition_compatibility.py"]}}
    with tempfile.TemporaryDirectory(prefix="grove-packs-") as run:
        temp = Path(run)
        project = temp / "author"
        report["source_sha256"] = verify.stage(ROOT, project)
        (project / ".compatibility-scratch").touch()
        env = os.environ.copy()
        home = temp / "data"
        home.mkdir()
        for name in ["HOME", "APPDATA", "LOCALAPPDATA", "USERPROFILE",
                     "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"]:
            env[name] = str(home)

        def execute(*flags):
            p = subprocess.run([engine, "--headless", "--no-header", "--fixed-fps", "60", *flags],
                               cwd=temp, text=True, env=env, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=180)
            if p.returncode or verify.FAILURE.search(p.stdout):
                raise RuntimeError(p.stdout)
            return p.stdout

        built = execute("--path", str(project), "--script", str(ROOT / PROBES[0]), "--", "--isolated-copy")
        rows = [json.loads(line[10:]) for line in built.splitlines() if line.startswith("ROUNDTRIP ")]
        if len(rows) != 14 or len({x["name"] for x in rows}) != 14:
            raise ValueError("Expected fourteen distinct example projects.")
        for row in rows:
            name = row["name"]
            if not name.isidentifier():
                raise ValueError("Invalid example name")
            pack = temp / (name + ".pck")
            (project / pack.name).rename(pack)
            start = ("--main-pack", str(pack), "--script")
            boot = execute(*start, str(ROOT / PROBES[1]))
            data, = [json.loads(line[5:]) for line in boot.splitlines() if line.startswith("BOOT ")]
            if row["title"] != data["title"] or data["capacity"] != row["capacity"]:
                raise ValueError("Pack identity or configured cache changed.")
            row["boot"] = data
            if name in INTERACT:
                probe = execute(*start, str(ROOT / "tests/pack_probe.gd"))
                if "Verified packed play " + row["title"] not in probe:
                    raise ValueError(probe)
                row["interaction"] = probe.strip()
            print(f"{row['title']} · round trip and pack · {data['peak']}/{data['capacity']} pages" +
                  (" · interaction passed" if "interaction" in row else ""), flush=True)
        if {r["name"] for r in rows if "interaction" in r} != INTERACT:
            raise ValueError("Incomplete interaction tests.")
        report.update(results=rows, passed=True)
    if args.report:
        with args.report.open("x", encoding="utf-8") as f:
            json.dump(report, f, indent=2, ensure_ascii=False)
            f.write("\n")


if __name__ == "__main__":
    main()
